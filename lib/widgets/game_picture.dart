import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../models/rom_result.dart';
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
          listenable: gamePictureChanges,
          builder: (_, _) {
            final game = rom ??
                RomResult(filePath: path, fileName: p.basename(path));
            return picturesOf(game).isEmpty
                ? ConsoleLogoPlate(
                    consoleId: consoleId,
                    width: width,
                    height: 32,
                    outlined: true)
                : Center(child: RomThumb(rom: game, size: 40));
          },
        ),
      );
}
