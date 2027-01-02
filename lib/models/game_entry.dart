import 'package:path/path.dart' as p;
import '../services/ra_service.dart';
import 'rom_version.dart';
import 'user_progress.dart';

/// One ROM's complete persisted state: the scan result plus, when matched, the
/// RetroAchievements [GameInfo] and the user's [UserProgress]. Stored inside a
/// system's JSON file (see [SystemData]).
class GameEntry {
  final String filePath;
  final String fileName;
  final int? fileSize;
  final String? md5;
  final int? gameId;
  final bool matched;
  final bool noMatch;
  final DateTime lastScanned;
  final GameInfo? gameInfo;
  final UserProgress? progress;

  /// Console id used for [md5]. A changed folder→console mapping invalidates
  /// the hash; scans re-hash on mismatch. Null (legacy) counts as stale.
  final int? hashConsoleId;

  /// Whether RetroAchievements accepts this file for [gameId].
  final RomVersion version;

  /// When the file came into the library: when a scan first saw it, or for a
  /// file that was already there, its date on the disk (see Library). Null
  /// until a scan has stored it.
  final DateTime? added;

  GameEntry({
    required this.filePath,
    required this.fileName,
    required this.fileSize,
    required this.md5,
    required this.gameId,
    required this.matched,
    required this.noMatch,
    required this.lastScanned,
    required this.gameInfo,
    required this.progress,
    this.hashConsoleId,
    this.version = RomVersion.supported,
    this.added,
  });

  /// A file that was listed but never hashed/matched.
  factory GameEntry.unscanned(String filePath,
          {int? fileSize, DateTime? lastScanned, DateTime? added}) =>
      GameEntry(
        filePath: filePath,
        fileName: p.basename(filePath),
        fileSize: fileSize,
        md5: null,
        gameId: null,
        matched: false,
        noMatch: false,
        lastScanned: lastScanned ?? DateTime.now(),
        gameInfo: null,
        progress: null,
        added: added,
      );

  /// Achievements can be earned with this file.
  bool get earnable => matched && version == RomVersion.supported;

  /// RA knows the game, but nothing about it is stored: up to 0.1.0 the lookup
  /// always failed for a version RA doesn't accept.
  bool get missesInfo => version != RomVersion.supported && gameInfo == null;

  GameEntry copyWith({
    int? fileSize,
    String? md5,
    int? gameId,
    bool? matched,
    bool? noMatch,
    DateTime? lastScanned,
    GameInfo? gameInfo,
    UserProgress? progress,
    int? hashConsoleId,
    RomVersion? version,
    DateTime? added,
  }) =>
      GameEntry(
        filePath: filePath,
        fileName: fileName,
        fileSize: fileSize ?? this.fileSize,
        md5: md5 ?? this.md5,
        gameId: gameId ?? this.gameId,
        matched: matched ?? this.matched,
        noMatch: noMatch ?? this.noMatch,
        lastScanned: lastScanned ?? this.lastScanned,
        gameInfo: gameInfo ?? this.gameInfo,
        progress:
            progress?.keepingAwardDate(this.progress?.highestAwardDate) ??
                this.progress,
        hashConsoleId: hashConsoleId ?? this.hashConsoleId,
        version: version ?? this.version,
        added: added ?? this.added,
      );

  factory GameEntry.fromJson(Map<String, dynamic> j) {
    // Up to 0.1.0 the lookup's id was stored as it came, version included.
    final rawId = (j['gameId'] as num?)?.toInt();
    final (gameId, version) =
        rawId == null ? (null, RomVersion.supported) : splitGameId(rawId);
    return GameEntry(
        filePath: j['filePath'] as String,
        fileName: j['fileName'] as String,
        fileSize: (j['fileSize'] as num?)?.toInt(),
        md5: j['md5'] as String?,
        gameId: gameId,
        matched: j['matched'] as bool? ?? false,
        noMatch: j['noMatch'] as bool? ?? false,
        lastScanned: DateTime.parse(j['lastScanned'] as String),
        gameInfo: j['gameInfo'] == null
            ? null
            : GameInfo.fromJson(j['gameInfo'] as Map<String, dynamic>),
        progress: j['progress'] == null
            ? null
            : UserProgress.fromJson(j['progress'] as Map<String, dynamic>),
        hashConsoleId: (j['hashConsoleId'] as num?)?.toInt(),
        version: RomVersion.values.asNameMap()[j['version']] ?? version,
        added: DateTime.tryParse(j['added'] as String? ?? ''),
      );
  }

  Map<String, dynamic> toJson() => {
        'filePath': filePath,
        'fileName': fileName,
        'fileSize': fileSize,
        'md5': md5,
        'gameId': gameId,
        'matched': matched,
        'noMatch': noMatch,
        'lastScanned': lastScanned.toIso8601String(),
        'gameInfo': gameInfo?.toJson(),
        'progress': progress?.toJson(),
        'hashConsoleId': hashConsoleId,
        if (version != RomVersion.supported) 'version': version.name,
        'added': ?added?.toIso8601String(),
      };
}
