import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../models/rom_result.dart';
import '../theme/ui_tokens.dart';
import '../services/scraper/scraped_store.dart';
import 'ra_image.dart';
import 'rom_actions.dart';

/// The listing thumbnail: the cover the user picked, else RA art when the ROM
/// is matched, else imported (Skraper) box art from disk, else the ROM's status
/// icon. Shared so every listing falls back the same way.
class RomThumb extends StatelessWidget {
  final RomResult rom;

  /// Side of the square thumbnail. Null fills whatever box the parent gives it
  /// (the grid tile's full-bleed art slot), which then owns the clipping.
  final double? size;

  /// RA image path to show when the ROM is matched. Callers pick which one:
  /// the row listing shows the icon, the grid its larger thumb.
  final String? raArt;

  const RomThumb({
    super.key,
    required this.rom,
    required this.size,
    this.raArt,
  });

  // A cover changes while its listing is on screen, or behind a dialog.
  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: ScrapedStore.instance,
        builder: (context, _) => _picture(context),
      );

  Widget _picture(BuildContext context) {
    // In-memory map lookup (no I/O): the store is loaded once at startup.
    final scraped = ScrapedStore.instance.get(rom.filePath);
    if (scraped?.chosenCover == null &&
        rom.status == RomStatus.supported &&
        raArt != null) {
      return RaImage(
        url: raImageUrl(raArt!),
        width: size,
        height: size,
        fit: BoxFit.cover,
        borderRadius: size == null ? null : context.ui.roundMd,
        error: _fallback(context),
        placeholder: SizedBox(
          width: size,
          height: size,
          child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
        ),
      );
    }
    final scrapedArt = scraped?.thumbPath;
    if (scrapedArt == null) return _fallback(context);
    final image = Image.file(
      File(scrapedArt),
      width: size,
      height: size,
      // Decode at thumbnail size: scraper PNGs are full covers and would
      // otherwise fill the image cache at native resolution per row.
      cacheWidth: ((size ?? 300) * 2).round(),
      fit: BoxFit.cover,
      errorBuilder: (_, _, _) => _fallback(context),
    );
    if (size == null) return image;
    return ClipRRect(borderRadius: context.ui.roundMd, child: image);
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
