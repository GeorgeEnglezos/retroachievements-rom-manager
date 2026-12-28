import 'ra_service.dart' show Achievement;

/// How many achievements the details dialog shows before "Show all".
const kAchievementPreview = 24;

/// The first [limit] achievements, earned ones first (each half keeps RA's
/// display order), plus what the rest of the set holds.
({
  List<Achievement> shown,
  int earnedShown,
  int earnedHidden,
  int lockedHidden,
  bool truncated,
})
previewAchievements(List<Achievement> list, {int limit = kAchievementPreview}) {
  final byOrder = [...list]
    ..sort((a, b) => a.displayOrder.compareTo(b.displayOrder));
  final ordered = [
    ...byOrder.where((a) => a.isEarned),
    ...byOrder.where((a) => !a.isEarned),
  ];
  final shown = ordered.take(limit).toList();
  final earned = ordered.where((a) => a.isEarned).length;
  final earnedShown = shown.where((a) => a.isEarned).length;
  return (
    shown: shown,
    earnedShown: earnedShown,
    earnedHidden: earned - earnedShown,
    lockedHidden: (ordered.length - earned) - (shown.length - earnedShown),
    truncated: ordered.length > limit,
  );
}

/// Points earned against the points the whole set is worth.
({int earned, int total}) pointsEarned(List<Achievement> list) {
  var earned = 0;
  var total = 0;
  for (final a in list) {
    total += a.points;
    if (a.isEarned) earned += a.points;
  }
  return (earned: earned, total: total);
}

/// Share of the game's [players] who earned an achievement, as a whole
/// percent. Null without a player count.
int? earnedPercent(int awarded, int? players) =>
    players == null || players <= 0 ? null : (awarded * 100 / players).round();

/// A release date in the shapes RA ("1998-09-12") and gamelist.xml
/// ("19980912T000000") use; null for free text.
DateTime? parseReleaseDate(String? raw) {
  final d = DateTime.tryParse(raw?.trim() ?? '');
  return d == null ? null : DateTime(d.year, d.month, d.day);
}

/// The release year, from a parsed date or a bare year in free text.
int? releaseYear(String? raw) {
  final d = parseReleaseDate(raw);
  if (d != null) return d.year;
  final m = RegExp(r'\b(19|20)\d\d\b').firstMatch(raw ?? '');
  return m == null ? null : int.parse(m.group(0)!);
}
