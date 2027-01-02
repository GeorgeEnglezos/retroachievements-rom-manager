import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/rom_result.dart';
import '../theme/ui_tokens.dart';
import '../services/game_art.dart';
import '../services/scraper/scraped_store.dart';
import 'ra_image.dart';
import 'rom_actions.dart';

/// What a game's picture can change with while it is on screen.
final gamePictureChanges =
    Listenable.merge([ScrapedStore.instance, gameArtListenable]);

/// The pictures of [rom] in the order set in Settings. An in-memory lookup: the
/// store is loaded once at startup.
List<ArtSource> picturesOf(RomResult rom) => gameArt(
    rom, ScrapedStore.instance.get(rom.filePath), gameArtListenable.value);

/// The listing thumbnail: the first of the game's pictures that loads, else the
/// ROM's status icon. Shared so every listing falls back the same way.
class RomThumb extends StatelessWidget {
  final RomResult rom;

  /// Side of the square thumbnail. Null fills whatever box the parent gives it
  /// (the grid tile's full-bleed art slot), which then owns the clipping.
  final double? size;

  /// The type of picture to show where the game has one.
  final GamePicture? picture;

  const RomThumb({
    super.key,
    required this.rom,
    required this.size,
    this.picture,
  });

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: gamePictureChanges,
        builder: (context, _) => _picture(context),
      );

  Widget _picture(BuildContext context) {
    final scraped = ScrapedStore.instance.get(rom.filePath);
    final images = scraped?.images;
    final logos = {?images?['marquee'], ?images?['wheel']};
    final typed = switch (picture) {
      null => const <ArtSource>[],
      final type => artOfType(type, rom, scraped),
    };
    return ArtImage(
      sources: [...typed, ...picturesOf(rom)],
      size: size,
      // Filling the square would cut the ends off a logo or a cartridge.
      fitOf: (art) =>
          logos.contains(art.file) || (typed.contains(art) && picture!.whole)
              ? BoxFit.contain
              : BoxFit.cover,
      fallback: _fallback(context),
    );
  }

  /// The status icon. Full-bleed callers get it on a filled panel, since a bare
  /// icon on a transparent box would leave a hole in the tile; so does a phone,
  /// whose rows line up on the thumbnail.
  Widget _fallback(BuildContext context) {
    final icon = romStatusIcon(rom);
    if (size != null && context.hasSideMenuLayout) return icon;
    final panel = ColoredBox(
        color: context.ui.surfaceAlt, child: Center(child: icon));
    return size == null ? panel : SizedBox.square(dimension: size, child: panel);
  }
}

/// The first of [sources] that loads, else [fallback].
class ArtImage extends StatelessWidget {
  final List<ArtSource> sources;

  /// Side of the square. Null fills the parent.
  final double? size;
  final BoxFit Function(ArtSource) fitOf;
  final Widget fallback;

  /// Width to decode a file at where [size] is null.
  final int decodeWidth;

  const ArtImage({
    super.key,
    required this.sources,
    required this.size,
    required this.fitOf,
    required this.fallback,
    this.decodeWidth = 600,
  });

  @override
  Widget build(BuildContext context) => _from(context, 0);

  Widget _from(BuildContext context, int i) {
    if (i >= sources.length) return fallback;
    final art = sources[i];
    final radius = size == null ? null : context.ui.roundMd;
    if (art.raPath case final path?) {
      return RaImage(
        url: raImageUrl(path),
        width: size,
        height: size,
        fit: fitOf(art),
        borderRadius: radius,
        error: i + 1 < sources.length
            ? Builder(builder: (context) => _from(context, i + 1))
            : fallback,
        placeholder: SizedBox(
          width: size,
          height: size,
          child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        ),
      );
    }
    final image = Image.file(
      File(art.file!),
      width: size,
      height: size,
      // Decode at thumbnail size: scraper PNGs are full covers and would
      // otherwise fill the image cache at native resolution per row.
      cacheWidth: size == null ? decodeWidth : (size! * 2).round(),
      fit: fitOf(art),
      errorBuilder: (context, _, _) => _from(context, i + 1),
    );
    return radius == null
        ? image
        : ClipRRect(borderRadius: radius, child: image);
  }
}
