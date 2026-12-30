import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../models/rom_result.dart';
import '../services/game_lookup.dart';
import '../services/library.dart';
import '../services/log_service.dart';
import '../services/ra_service.dart';
import '../strings.dart';
import 'require_credentials.dart';

/// The matched half of the folder view's fetch: re-pulls one game's info and
/// progress, writes them to its system file and onto [rom], and says how it
/// went. True when it worked. Without [systemPath] it is looked up.
Future<bool> syncRomProgress(
  BuildContext context,
  RomResult rom, {
  String? systemPath,
  required Library library,
}) async {
  final gameId = rom.gameId;
  if (gameId == null) return false;
  final credentials = await requireCredentials(context);
  if (credentials == null || !context.mounted) return false;
  final messenger = ScaffoldMessenger.of(context);
  try {
    final path = systemPath ??
        (await library.summaries())
            .map((s) => s.systemPath)
            .firstWhere((s) => p.isWithin(s, rom.filePath));
    final (info, progress) = await RaService(
      username: credentials.$1,
      apiKey: credentials.$2,
    ).getGameInfoAndUserProgress(gameId);
    final data = await library.load(path);
    await library.save(
      data.copyWith(
        games: [
          for (final g in data.games)
            g.filePath == rom.filePath
                ? g.copyWith(
                    gameInfo: info,
                    progress: progress,
                    lastScanned: DateTime.now(),
                  )
                : g,
        ],
      ),
    );
    applyGameInfo(rom, info);
    applyProgress(rom, progress);
    messenger.showSnackBar(
      const SnackBar(content: Text(LibraryStrings.progressSynced)),
    );
    return true;
  } catch (e) {
    LogService.error('syncRomProgress', 'game $gameId: $e');
    messenger.showSnackBar(
      SnackBar(content: Text(LibraryStrings.syncProgressFailed(e))),
    );
    return false;
  }
}
