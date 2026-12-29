// In-memory stats for a single subfolder, shown on the home grid. Rebuilt from
// the home index on each read (not persisted itself).
class FolderStats {
  final String path;
  int totalGames; // number of ROM files found
  // Games as the listing shows them: a multi-disc set or a Switch title (base
  // + updates + DLC) counts once. This is the count to display.
  int titles;
  int totalSizeBytes; // combined size of those ROM files
  int gamesWithAchievements; // ROMs confirmed to have achievements (last scan)
  int matchedTitles; // the [titles] that have achievements
  int gamesScanned; // ROMs resolved (supported + unsupported) last scan
  DateTime? lastScanned;

  FolderStats({
    required this.path,
    this.totalGames = 0,
    int? titles,
    this.totalSizeBytes = 0,
    this.gamesWithAchievements = 0,
    int? matchedTitles,
    this.gamesScanned = 0,
    this.lastScanned,
  }) : titles = titles ?? totalGames,
       matchedTitles = matchedTitles ?? gamesWithAchievements;

  // Percentage of games that have achievements, or null if never scanned.
  double? get achievementPercent => lastScanned == null || totalGames == 0
      ? null
      : gamesWithAchievements * 100 / totalGames;
}

String formatBytes(int bytes) {
  const kb = 1 << 10, mb = 1 << 20, gb = 1 << 30;
  if (bytes >= gb) return '${(bytes / gb).toStringAsFixed(1)} GB';
  if (bytes >= mb) return '${(bytes / mb).toStringAsFixed(1)} MB';
  if (bytes >= kb) return '${(bytes / kb).toStringAsFixed(1)} KB';
  return '$bytes B';
}

// Short form for large tallies (players, achievements earned): 1.2K, 3.4M.
String compactCount(int n) {
  if (n >= 1000000) return '${(n / 1000000).toStringAsFixed(1)}M';
  if (n >= 1000) return '${(n / 1000).toStringAsFixed(1)}K';
  return '$n';
}

// Full count with thousands separators: 1307 -> 1,307.
String groupedCount(int n) {
  final digits = n.abs().toString();
  final out = StringBuffer(n < 0 ? '-' : '');
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
    out.write(digits[i]);
  }
  return out.toString();
}

// Fraction of achievements earned, clamped to [0, 1]; 0 when there is no set.
double achievementFraction(int earned, int total) =>
    total == 0 ? 0.0 : (earned / total).clamp(0.0, 1.0);

// At or above this ratio (but not yet mastered) a game counts as "near
// complete": the quickest mastery candidates.
const kNearMasteryRatio = 0.8;
