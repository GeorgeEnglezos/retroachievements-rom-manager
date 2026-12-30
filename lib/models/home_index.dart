import 'rom_version.dart';

/// Per-system summary shown on the home grid (no disk walk needed to render).
class SystemSummary {
  final String systemPath;
  final String systemId;
  final String name;
  final int? consoleId;
  final int totalGames;
  // Listing entries: a multi-disc set or a Switch title counts once.
  final int titles;
  final int gamesScanned;
  final int gamesWithAchievements;
  // The [titles] that have achievements.
  final int matchedTitles;
  final int totalSizeBytes;
  final DateTime? lastScanned;

  SystemSummary({
    required this.systemPath,
    required this.systemId,
    required this.name,
    required this.consoleId,
    required this.totalGames,
    int? titles,
    required this.gamesScanned,
    required this.gamesWithAchievements,
    int? matchedTitles,
    required this.totalSizeBytes,
    required this.lastScanned,
  }) : titles = titles ?? totalGames,
       matchedTitles = matchedTitles ?? gamesWithAchievements;
}

/// One lean row per ROM, enough to render a search result and group it by
/// system, and to compute the "Played" playlist (earnedAchievements > 0).
/// Full game detail is loaded from the system file on tap.
class SearchIndexEntry {
  final String? title;
  final String fileName;
  final String filePath;
  final String systemPath;
  final String systemName;
  final int? gameId;
  final bool matched;
  final bool noMatch;
  final String? md5;
  final String? icon;
  final int? earnedAchievements;
  final int? achievementCount;
  final int? fileSize;
  final RomVersion version;

  SearchIndexEntry({
    required this.title,
    required this.fileName,
    required this.filePath,
    required this.systemPath,
    required this.systemName,
    required this.gameId,
    required this.matched,
    required this.noMatch,
    required this.md5,
    required this.icon,
    required this.earnedAchievements,
    this.achievementCount,
    this.fileSize,
    this.version = RomVersion.supported,
  });

  /// Achievements can be earned with this file.
  bool get earnable => matched && version == RomVersion.supported;
}
