import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui show PathMetric;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../models/rom_result.dart';
import '../models/scraped_game.dart';
import '../services/game_art.dart';
import '../services/log_service.dart';
import '../services/ra_image_cache.dart';
import '../services/scraper/artwork_download.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'change_cover_dialog.dart';
import 'image_viewer.dart';
import 'ra_image.dart';
import 'rom_thumb.dart';
import 'ui/ui_focusable.dart';

enum _Pick { use, view, automatic, remove }

/// A game's icon, large, with its other pictures beside it. Dragging one onto
/// the icon, or picking "Use as icon" from its menu, makes it the icon.
class GameIconSlot extends StatefulWidget {
  final RomResult rom;
  final ScrapedGame? scraped;

  /// Every file of the game: they share the icon.
  final List<String> romPaths;

  /// Side of the icon.
  final double side;

  /// For a low window: what to do is said over the pictures, not under them.
  final bool compact;

  /// Shown where the game has no picture at all.
  final Widget fallback;

  /// The icon or the pictures changed, in [ScrapedStore].
  final VoidCallback onChanged;
  final ArtworkDownloads? downloads;
  final Future<String?> Function(String title) pick;

  const GameIconSlot({
    super.key,
    required this.rom,
    required this.scraped,
    required this.romPaths,
    required this.fallback,
    required this.onChanged,
    this.side = 160,
    this.compact = false,
    this.downloads,
    this.pick = pickPicture,
  });

  @override
  State<GameIconSlot> createState() => _GameIconSlotState();
}

class _GameIconSlotState extends State<GameIconSlot> {
  static const _gap = 8.0;

  bool _dragging = false;
  bool _busy = false;

  ArtworkDownloads get _downloads =>
      widget.downloads ?? ArtworkDownloads.instance;
  Map<String, String> get _images => widget.scraped?.images ?? const {};
  bool get _picked => _images.containsKey(ScrapedGame.icon);

  /// Added here by hand, so it can be taken away again.
  bool _isAdded(ArtSource art) =>
      art.file != null &&
      _images.entries.any(
        (e) => e.key.startsWith(ScrapedGame.added) && e.value == art.file,
      );

  /// A logo or a cut-out: filling a square would cut its ends off.
  bool _isCutOut(ArtSource art) =>
      art.file != null &&
      const [
        'marquee',
        'wheel',
        'box3d',
        'media',
        'support',
      ].any((k) => _images[k] == art.file);

  Future<void> _change(Future<void> Function() change) async {
    if (_busy) return;
    _busy = true;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await change();
      if (mounted) widget.onChanged();
    } on FileSystemException catch (e) {
      LogService.error('GameIconSlot', 'icon not saved', err: e);
      messenger?.showSnackBar(
        const SnackBar(content: Text(IconStrings.notSaved)),
      );
    } finally {
      _busy = false;
    }
  }

  void _use(ArtSource art) =>
      _change(() => _downloads.setIcon(widget.romPaths, art));

  Future<void> _add() async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    void say(String text) =>
        messenger?.showSnackBar(SnackBar(content: Text(text)));
    final String? path;
    try {
      path = await widget.pick(IconStrings.fileDialog);
    } catch (_) {
      say(SettingsStrings.filePickerFailed);
      return;
    }
    if (path == null || !mounted) return;
    final file = File(path);
    await _change(() async {
      final Uint8List picture = await file.readAsBytes();
      if (!await canShowPicture(picture)) {
        say(CoverStrings.badPicture);
        return;
      }
      await _downloads.addPicture(
        widget.romPaths,
        picture,
        p.extension(file.path),
      );
    });
  }

  void _view(ArtSource art) => showImageViewer(
    context,
    art.file != null
        ? FileImage(File(art.file!))
        : CachedNetworkImageProvider(
            raImageUrl(art.raPath!),
            cacheManager: raCacheManager,
          ),
  );

  /// What can be done with [art], under the tile it was opened from.
  Future<void> _menu(
    BuildContext tile,
    ArtSource art, {
    required bool isIcon,
  }) async {
    final box = tile.findRenderObject()! as RenderBox;
    final overlay =
        Overlay.of(tile).context.findRenderObject()! as RenderBox;
    final at = box.localToGlobal(
      Offset(0, box.size.height + 4),
      ancestor: overlay,
    );
    PopupMenuItem<_Pick> item(_Pick value, IconData icon, String label) =>
        PopupMenuItem(
          value: value,
          height: 44,
          child: Row(
            children: [
              Icon(icon, size: 18, color: context.ui.text),
              const SizedBox(width: 10),
              Flexible(child: Text(label, style: context.ui.body)),
            ],
          ),
        );
    final picked = await showMenu<_Pick>(
      context: context,
      position: RelativeRect.fromRect(
        at & Size(box.size.width, 0),
        Offset.zero & overlay.size,
      ),
      items: [
        if (!isIcon) item(_Pick.use, Icons.check, IconStrings.use),
        item(_Pick.view, Icons.zoom_in, IconStrings.view),
        if (isIcon && _picked)
          item(_Pick.automatic, Icons.undo, IconStrings.automatic),
        if (_isAdded(art))
          item(_Pick.remove, Icons.delete_outline, IconStrings.remove),
      ],
    );
    if (!mounted) return;
    switch (picked) {
      case _Pick.use:
        _use(art);
      case _Pick.view:
        _view(art);
      case _Pick.automatic:
        await _change(() => _downloads.resetIcon(widget.romPaths));
      case _Pick.remove:
        await _change(
          () => _downloads.removePicture(widget.romPaths, art.file!),
        );
      case null:
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: gameArtListenable,
    builder: (context, order, _) {
      final pictures = gameArt(widget.rom, widget.scraped, order);
      // RetroAchievements' own title screen is the same picture.
      final title = widget.rom.imageTitle;
      if (title != null && pictures.any((a) => a.raPath == title)) {
        pictures.removeWhere(
          (a) =>
              a.file != null &&
              a.file == _images['title'] &&
              a.file != _images[ScrapedGame.icon],
        );
      }
      final others = pictures.skip(1).toList();
      return LayoutBuilder(
        builder: (context, c) => _layout(c.maxWidth, pictures, others),
      );
    },
  );

  Widget _layout(double width, List<ArtSource> all, List<ArtSource> others) {
    final ui = context.ui;
    final side = widget.side;
    final beside = width - side - 16;
    // Two rows beside the icon are as high as it is; the rest goes under it.
    final columns = math.max(2, (beside + _gap) ~/ (120 + _gap));
    final size = Size(
      ((beside - _gap * (columns - 1)) / columns).floorToDouble(),
      (side - _gap) / 2,
    );
    final tiles = [
      for (final (i, art) in others.indexed)
        SizedBox.fromSize(
          size: size,
          child: _tile(art, size, IconStrings.picture(i + 1, others.length)),
        ),
      SizedBox.fromSize(size: size, child: _AddTile(onTap: _add)),
    ];
    Widget wrap(Iterable<Widget> tiles) =>
        Wrap(spacing: _gap, runSpacing: _gap, children: [...tiles]);
    final label = ui.body.copyWith(
      fontSize: 13,
      height: 18 / 13,
      fontWeight: FontWeight.w600,
    );
    final touch = defaultTargetPlatform == TargetPlatform.android;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: side,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(IconStrings.icon, style: label),
                  const SizedBox(height: 6),
                  _slot(all),
                ],
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    !widget.compact || others.isEmpty
                        ? IconStrings.others
                        : touch
                        ? IconStrings.shortHelpTouch
                        : IconStrings.shortHelp,
                    style: label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  wrap(tiles.take(columns * 2)),
                ],
              ),
            ),
          ],
        ),
        if (tiles.length > columns * 2) ...[
          const SizedBox(height: _gap),
          wrap(tiles.skip(columns * 2)),
        ],
        if (!widget.compact) ...[
          const SizedBox(height: _gap),
          Text(
            _dragging || others.isEmpty
                ? IconStrings.usedIn
                : touch
                ? IconStrings.helpTouch
                : IconStrings.help,
            style: ui.body.copyWith(
              fontSize: 13,
              height: 18 / 13,
              color: ui.muted,
            ),
          ),
        ],
      ],
    );
  }

  /// The icon as lists show it, and where a picture is dropped.
  Widget _slot(List<ArtSource> all) {
    final ui = context.ui;
    final side = widget.side;
    final icon = all.firstOrNull;
    return DragTarget<ArtSource>(
      key: const Key('gameIcon'),
      onAcceptWithDetails: (d) => _use(d.data),
      builder: (context, over, _) => _Tappable(
        label: IconStrings.icon,
        onTap: icon == null
            ? null
            : (tile) => _menu(tile, icon, isIcon: true),
        child: Container(
          width: side,
          height: side,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: ui.surfaceAlt,
            borderRadius: ui.roundMd,
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: ui.roundMd,
            border: Border.all(
              color: _dragging ? ui.accent : ui.hairline,
              width: _dragging ? 3 : 1,
            ),
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Opacity(
                opacity: _dragging ? 0.45 : 1,
                child: ArtImage(
                  // A new icon starts over from its own picture.
                  key: ValueKey(icon),
                  sources: all,
                  size: null,
                  fitOf: (a) => _isCutOut(a) ? BoxFit.contain : BoxFit.cover,
                  fallback: widget.fallback,
                ),
              ),
              if (_dragging)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(
                    margin: const EdgeInsets.all(8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: ui.primary,
                      borderRadius: ui.roundSm,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        IconStrings.drop,
                        style: ui.body.copyWith(
                          fontSize: 13,
                          height: 18 / 13,
                          fontWeight: FontWeight.w600,
                          color: ui.onPrimary,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tile(ArtSource art, Size size, String label) {
    final ui = context.ui;
    final framed = Container(
      width: size.width,
      height: size.height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(color: ui.surface, borderRadius: ui.roundMd),
      foregroundDecoration: BoxDecoration(
        borderRadius: ui.roundMd,
        border: Border.all(color: ui.hairline),
      ),
      child: ArtImage(
        key: ValueKey(art),
        sources: [art],
        size: null,
        decodeWidth: 320,
        fitOf: (a) => _isCutOut(a) ? BoxFit.contain : BoxFit.cover,
        fallback: Icon(Icons.broken_image, size: 24, color: ui.muted),
      ),
    );
    final tile = _Tappable(
      label: label,
      onTap: (tile) => _menu(tile, art, isIcon: false),
      child: framed,
    );
    final feedback = Material(
      elevation: 8,
      borderRadius: ui.roundMd,
      color: Colors.transparent,
      child: framed,
    );
    final gone = Container(
      decoration: BoxDecoration(
        color: ui.surfaceAlt,
        borderRadius: ui.roundMd,
        border: Border.all(color: ui.hairline),
      ),
    );
    void started() => setState(() => _dragging = true);
    void ended(DraggableDetails _) {
      if (mounted) setState(() => _dragging = false);
    }

    // On a touch screen a plain drag scrolls the page.
    return defaultTargetPlatform == TargetPlatform.android
        ? LongPressDraggable<ArtSource>(
            data: art,
            onDragStarted: started,
            onDragEnd: ended,
            feedback: feedback,
            childWhenDragging: gone,
            child: tile,
          )
        : Draggable<ArtSource>(
            data: art,
            onDragStarted: started,
            onDragEnd: ended,
            feedback: feedback,
            childWhenDragging: gone,
            child: tile,
          );
  }
}

/// A picture that opens something, by pointer, key or controller.
class _Tappable extends StatelessWidget {
  final String label;
  final void Function(BuildContext tile)? onTap;
  final Widget child;

  const _Tappable({
    required this.label,
    required this.onTap,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final tap = onTap == null ? null : () => onTap!(context);
    return Semantics(
      button: tap != null,
      label: label,
      child: UiFocusable(
        borderRadius: context.ui.roundMd,
        flourish: FocusFlourish.none,
        showShadow: false,
        onPressed: tap,
        child: MouseRegion(
          cursor: tap == null ? MouseCursor.defer : SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: tap,
            child: child,
          ),
        ),
      ),
    );
  }
}

class _AddTile extends StatelessWidget {
  final VoidCallback onTap;
  const _AddTile({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return Tooltip(
      message: IconStrings.addHelp,
      child: _Tappable(
        label: IconStrings.add,
        onTap: (_) => onTap(),
        child: CustomPaint(
          painter: _Dashes(ui.border, ui.roundMd),
          child: Padding(
            padding: const EdgeInsets.all(6),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: ExcludeSemantics(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add, size: 20, color: ui.muted),
                    const SizedBox(height: 2),
                    Text(
                      IconStrings.add,
                      style: ui.body.copyWith(
                        fontSize: 13,
                        height: 16 / 13,
                        color: ui.muted,
                      ),
                    ),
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

/// A dashed outline: an empty place to fill.
class _Dashes extends CustomPainter {
  final Color color;
  final BorderRadius radius;
  const _Dashes(this.color, this.radius);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..color = color;
    final outline = Path()
      ..addRRect(radius.toRRect((Offset.zero & size).deflate(0.5)));
    for (final ui.PathMetric line in outline.computeMetrics()) {
      for (var at = 0.0; at < line.length; at += 7) {
        canvas.drawPath(line.extractPath(at, at + 4), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Dashes old) =>
      old.color != color || old.radius != radius;
}
