import '../models/folder_stats.dart' show achievementFraction;
import '../models/home_index.dart';
import '../models/rom_result.dart';
import 'credentials.dart';
import 'display_name.dart';
import 'game_lookup.dart'
    show applyGameInfo, applyProgress, romFromEntry, saveGameDetail;
import 'library.dart';
import 'log_service.dart';
import 'member_key.dart';
import 'ra_service.dart' show RaAward, RaService;
import 'recommender.dart';
import 'play_view.dart';

/// Headline counts for the dashboard's stat strip.
class DashboardStats {
  final int totalGames; // every game across every system (matched or not)
  final int systems;
  final int mastered; // sets fully earned on casual
  final int beaten; // games with any RA award
  final int achievementsEarned;
  final int totalSizeBytes;

  const DashboardStats({
    required this.totalGames,
    required this.systems,
    required this.mastered,
    this.beaten = 0,
    required this.achievementsEarned,
    required this.totalSizeBytes,
  });

  static const empty = DashboardStats(
    totalGames: 0,
    systems: 0,
    mastered: 0,
    achievementsEarned: 0,
    totalSizeBytes: 0,
  );
}

/// The Home dashboard, assembled from the matched games already loaded by the
/// screen. A transient view-model over mutable [RomResult]s, not persisted.
class HomeDashboard {
  /// The single featured game (closest to a mastery badge, else a fallback).
  final RomResult? spotlight;

  /// The second featured game: closest to RA's "beaten" award (a started game
  /// not yet beaten), or null when every started game is already beaten.
  final RomResult? beatSpotlight;

  /// In-progress games, most recently played first.
  final List<RomResult> continuePlaying;

  /// In-progress games, highest completion first (fastest masteries).
  final List<RomResult> closestToMastery;

  /// Started games RA hasn't counted as beaten yet, highest completion first.
  final List<RomResult> closestToBeat;

  /// Never-played games with the biggest communities.
  final List<RomResult> popularUnplayed;

  final DashboardStats stats;

  const HomeDashboard({
    required this.spotlight,
    required this.beatSpotlight,
    required this.continuePlaying,
    required this.closestToMastery,
    this.closestToBeat = const [],
    required this.popularUnplayed,
    required this.stats,
  });

  bool get hasContent =>
      spotlight != null ||
      continuePlaying.isNotEmpty ||
      closestToMastery.isNotEmpty ||
      popularUnplayed.isNotEmpty;
}

int _total(RomResult r) => r.achievementCount ?? 0;
int _earned(RomResult r) => r.earnedAchievements ?? 0;
double _ratio(RomResult r) => achievementFraction(_earned(r), _total(r));
bool _mastered(RomResult r) => _total(r) > 0 && _earned(r) >= _total(r);

/// True once RA has recorded any award tier (beaten or better). A missing award
/// (null / none) reads as not-yet-beaten, which is corrected on the next sweep.
bool _beaten(RomResult r) {
  final a = r.highestAward;
  return a != null && a != RaAward.none;
}

final _epoch = DateTime.fromMillisecondsSinceEpoch(0);

/// The library's matched games (each carrying its system's display name, per
/// the "full system names" setting) plus the system summaries, walked once.
/// Shared by every read-only surface: the home dashboard screen and all three
/// big-picture content tabs derive from this.
Future<(List<RomResult>, List<SystemSummary>)> loadMatchedGames(
    {Library? library}) async {
  final (_, matched, summaries) = await loadGames(library: library);
  return (matched, summaries);
}

/// Every game of the library, the matched ones among them (the same objects)
/// and the system summaries.
Future<(List<RomResult>, List<RomResult>, List<SystemSummary>)> loadGames(
    {Library? library}) async {
  final lib = library ?? Library.instance;
  final summaries = await lib.summaries();
  final games = <RomResult>[];
  final matched = <RomResult>[];
  for (final s in summaries) {
    final data = await lib.load(s.systemPath);
    final name = displayNameFor(
      mode: nameModeListenable.value,
      consoleId: s.consoleId,
      folderPaths: [s.systemPath],
    );
    for (final e in data.games) {
      final rom = romFromEntry(e, consoleId: s.consoleId, consoleName: name);
      rom.consoleName ??= name;
      games.add(rom);
      // Nothing to suggest for a file no achievement can be earned with.
      if (e.earnable && e.gameInfo != null) matched.add(rom);
    }
  }
  return (games, matched, summaries);
}

/// Games whose banner art was already fetched this session, so a game RA has
/// no screenshot or box art for isn't re-fetched on every Home reload. Without
/// it the save below (which notifies the library, which reloads Home) would
/// loop on such a game.
/// ponytail: in-memory only, so it re-tries once per app run; persist a
/// "detail fetched" flag on the entry if that ever costs a visible request.
final _homeArtFetched = <int>{};

/// Fills in the artwork of the [games] Home shows, the first ones first. A
/// scan deliberately skips the per-game detail call, so a game the user has
/// never opened carries only its icon: no box for a cover, no screenshot for a
/// banner. This fetches the detail for those alone (at most one request each)
/// and persists it, so the next Home load is free. Silent on failure: they
/// keep what they showed.
Future<void> fetchHomeArt(
  Iterable<RomResult> games, {
  required Library library,
  RaService? service,
}) async {
  final seen = <int>{};
  final targets = games
      .where((r) =>
          r.status == RomStatus.supported &&
          r.heroArt == null &&
          r.gameId != null &&
          !_homeArtFetched.contains(r.gameId) &&
          seen.add(r.gameId!))
      .toList();
  if (targets.isEmpty) return;

  var ra = service;
  if (ra == null) {
    final creds = await savedCredentials();
    if (creds == null) return;
    ra = RaService(username: creds.$1, apiKey: creds.$2);
  }

  // All at once: Home reloads, and asks again, while these are on their way.
  _homeArtFetched.addAll(seen);
  // Each save reloads Home, so a few games are saved together.
  final ready = <Future<void> Function()>[];
  Future<void> save() async {
    for (final f in ready) {
      await f();
    }
    ready.clear();
  }

  var failed = 0;
  for (final (i, rom) in targets.indexed) {
    try {
      final (info, progress) = await ra.getGameInfoAndUserProgress(rom.gameId!);
      failed = 0;
      // The library's own display name for the system beats RA's, which is what
      // every other row on Home shows.
      final systemName = rom.consoleName;
      applyGameInfo(rom, info);
      applyProgress(rom, progress);
      if (systemName != null) rom.consoleName = systemName;
      ready.add(() => saveGameDetail(rom.filePath,
          info: info, progress: progress, library: library));
    } catch (e) {
      LogService.error('Home/art', 'game ${rom.gameId}: $e');
      // No connection, most likely: the rest can wait for the next load.
      if (++failed == 3) {
        _homeArtFetched.removeAll([for (final r in targets.skip(i + 1)) r.gameId]);
        break;
      }
    }
    if (ready.length == 8) await save();
  }
  await save();
}

/// The first game in [games] not in [ignoredKeys], or null when every
/// candidate has been dismissed. Used to pick the mastery/beat spotlight so a
/// dismissed game falls through to the next candidate instead of hiding the
/// hero outright.
RomResult? _firstEligible(Iterable<RomResult> games, Set<String> ignoredKeys) {
  for (final r in games) {
    if (!ignoredKeys.contains(memberKeyFor(gameId: r.gameId, version: r.version, filePath: r.filePath))) {
      return r;
    }
  }
  return null;
}

/// Builds the dashboard from the supported games in the library. Pure, no I/O.
/// The ranked buckets reuse [Recommender] so Home and Play Next agree; the
/// spotlight and "continue playing" ordering are Home-specific. [systems] feeds
/// the stat strip; pass the library summaries.
HomeDashboard buildHomeDashboard(
  List<RomResult> games, {
  List<SystemSummary> systems = const [],
  int limit = 12,
  Set<String> ignoredKeys = const {},
}) {
  // One entry per game across every bucket and the stat strip, by the same rule
  // the recommender uses.
  final withSet = dedupeByGame(
    games.where((r) => _total(r) > 0),
    key: (r) => r.gameId ?? r.filePath,
    earned: _earned,
  );
  final byPath = {for (final r in withSet) r.filePath: r};

  final recs = Recommender.build([
    for (final r in withSet)
      RecGame(
        title: listingTitle(r.gameTitle, r.fileName),
        systemName: r.consoleName ?? '',
        filePath: r.filePath,
        gameId: r.gameId,
        total: _total(r),
        earned: _earned(r),
        hardcoreEarned: r.earnedHardcore ?? 0,
        players: r.numPlayersCasual ?? 0,
      ),
  ], limit: limit);
  List<RomResult> lookup(List<RecGame> l) =>
      [for (final g in l) ?byPath[g.filePath]];

  final closest = lookup(recs.closestToMastery);
  final popular = lookup(recs.popularUnplayed);

  final continuePlaying = withSet
      .where((r) => _earned(r) > 0 && !_mastered(r))
      .toList()
    ..sort((a, b) => (b.lastPlayed ?? _epoch).compareTo(a.lastPlayed ?? _epoch));

  // Prefer a mastery target; fall back to whatever the library can offer so a
  // library with only unplayed games still gets a hero. Skips games dismissed
  // via [ignoredKeys], falling through to the next candidate in each bucket.
  final spotlight = _firstEligible(closest, ignoredKeys) ??
      _firstEligible(continuePlaying, ignoredKeys) ??
      _firstEligible(popular, ignoredKeys);

  // Started but not yet beaten, most-complete first. ponytail: completion % is
  // a proxy for closeness-to-beaten; the true signal is remaining progression /
  // win-condition achievements, which we don't fetch in the bulk sweep. Upgrade
  // to rank on those once achievement Type is swept. Excludes the mastery
  // spotlight so the two heroes never feature the same game.
  final unbeaten = withSet
      .where((r) => _earned(r) > 0 && !_mastered(r) && !_beaten(r))
      .toList()
    ..sort((a, b) => _ratio(b).compareTo(_ratio(a)));
  final beatSpotlight = _firstEligible(
      unbeaten.where((r) => r.filePath != spotlight?.filePath), ignoredKeys);

  return HomeDashboard(
    spotlight: spotlight,
    beatSpotlight: beatSpotlight,
    continuePlaying: continuePlaying.take(limit).toList(),
    closestToMastery: closest,
    closestToBeat: unbeaten.take(limit).toList(),
    popularUnplayed: popular,
    stats: DashboardStats(
      totalGames: systems.fold(0, (s, e) => s + e.titles),
      systems: systems.length,
      mastered: withSet.where(_mastered).length,
      beaten: withSet.where(_beaten).length,
      achievementsEarned: withSet.fold(0, (s, r) => s + _earned(r)),
      totalSizeBytes: systems.fold(0, (s, e) => s + e.totalSizeBytes),
    ),
  );
}
