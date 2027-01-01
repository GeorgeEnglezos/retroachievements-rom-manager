import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../models/rom_result.dart';
import '../services/scraper/scraped_store.dart';
import 'folder_card.dart' show ConsoleLogoPlate;
import 'rom_thumb.dart';

/// The picture of the game in a file for a row of a list: its cover, else the
/// logo of its console. Both take the same width, so names line up.
class GamePicture extends StatelessWidget {
  final String path;
  final int? consoleId;

  /// What the library knows of it, for RetroAchievements art.
  final RomResult? rom;
  final double width;

  const GamePicture({
    super.key,
    required this.path,
    required this.consoleId,
    this.rom,
    this.width = 56,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        child: ListenableBuilder(
          listenable: ScrapedStore.instance,
          builder: (_, _) {
            final game = rom ??
                RomResult(filePath: path, fileName: p.basename(path));
            final art =
                game.status == RomStatus.supported ? game.thumbArt : null;
            return art == null &&
                    ScrapedStore.instance.get(path)?.thumbPath == null
                ? ConsoleLogoPlate(
                    consoleId: consoleId,
                    width: width,
                    height: 32,
                    outlined: true)
                : Center(child: RomThumb(rom: game, size: 40, raArt: art));
          },
        ),
      );
}
