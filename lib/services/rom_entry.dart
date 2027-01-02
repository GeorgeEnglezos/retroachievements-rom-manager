import '../models/game_entry.dart';
import '../models/rom_result.dart';
import '../models/user_progress.dart';
import 'ra_service.dart';

// States a row passes through without learning anything new about the file: a
// fetch in flight, a failed one, or a disc format that cannot be hashed here.
// The row then holds no match data, so saving it would erase what is stored.
const _transient = {
  RomStatus.checking,
  RomStatus.error,
  RomStatus.unsupportedFormat,
};

/// The [GameEntry] to persist for the row [r]: the inverse of [romFromEntry].
///
/// A row is a smaller view of an entry. It carries no achievement list and no
/// scan time, so [stored], the entry last saved for the same file, supplies
/// them; otherwise every save from the folder view wipes the list and
/// re-stamps the scan time of every game. Built field by field rather than
/// with [GameEntry.copyWith], because copyWith cannot clear a field and a row
/// that is no longer a match must drop its info and progress.
GameEntry entryFromRom(RomResult r, GameEntry? stored) {
  if (stored != null && _transient.contains(r.status)) {
    return stored.copyWith(fileSize: r.fileSize);
  }
  final gameId = r.gameId;
  // Only the same game's stored list and progress are still true of this file.
  final sameGame = stored != null && stored.gameId == gameId;
  final earned = r.earnedAchievements;
  return GameEntry(
    filePath: r.filePath,
    fileName: r.fileName,
    fileSize: r.fileSize,
    md5: r.md5Hash,
    gameId: gameId,
    matched: r.status == RomStatus.supported,
    noMatch: r.status == RomStatus.unsupported,
    lastScanned: stored?.lastScanned ?? DateTime.now(),
    added: stored?.added ?? r.added,
    hashConsoleId: r.hashConsoleId,
    version: r.version,
    gameInfo: _gameInfo(r),
    // Progress belongs to a game: a row with no game id has none to keep.
    // A matched game with no info (detail call failed) still has progress, but
    // romFromEntry gives its row none, so the stored copy is the only source.
    progress: gameId == null
        ? null
        : earned == null
            ? (sameGame ? stored.progress : null)
            : UserProgress(
                gameId: gameId,
                earnedAchievements: earned,
                earnedHardcore: r.earnedHardcore ?? 0,
                lastPlayed: r.lastPlayed,
                highestAward: r.highestAward ?? RaAward.none,
                highestAwardDate: r.highestAwardDate,
                achievements: sameGame
                    ? stored.progress?.achievements ?? const []
                    : const [],
              ).keepingAwardDate(
                sameGame ? stored.progress?.highestAwardDate : null,
              ),
  );
}

GameInfo? _gameInfo(RomResult r) {
  if (r.status != RomStatus.supported || r.gameId == null) return null;
  // A row whose detail fetch failed reads as supported but carries only the
  // "Game #id" placeholder. Persisting that as real GameInfo would bake the
  // placeholder in: later scans would treat the entry as resolved and reuse
  // it forever. Leave it null so a rescan still fetches the real thing.
  if (r.achievementCount == null) return null;
  return GameInfo(
    gameId: r.gameId!,
    title: r.gameTitle ?? '',
    consoleName: r.consoleName ?? '',
    consoleId: r.consoleId,
    achievementCount: r.achievementCount ?? 0,
    imageIcon: r.imageIcon,
    imageBoxArt: r.imageBoxArt,
    imageTitle: r.imageTitle,
    imageIngame: r.imageIngame,
    publisher: r.publisher,
    developer: r.developer,
    genre: r.genre,
    released: r.released,
    setCreated: r.setCreated,
    setUpdated: r.setUpdated,
    points: r.points,
    numPlayersCasual: r.numPlayersCasual ?? 0,
  );
}
