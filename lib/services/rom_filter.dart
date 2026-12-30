import '../models/folder_sort.dart';
import '../models/folder_stats.dart' show achievementFraction, kNearMasteryRatio;
import '../models/rom_result.dart';
import '../models/rom_tags.dart';
import 'disc_grouping.dart';
import 'least_played_score.dart';
import 'member_key.dart';

enum ProgressState { notStarted, started, nearComplete, mastered }

/// The status filter's five choices. Each game lands in exactly one, so
/// ticking several adds their games together.
enum StatusChoice { matched, notOnRa, notFetched, error, matchedNoSet }

/// The status choice [rom] belongs to. Games the console or RA doesn't know
/// read as not on RetroAchievements; a game being checked is still unfetched;
/// a disc that can't be hashed counts as an error.
StatusChoice statusChoiceOf(RomResult rom) => switch (rom.status) {
      RomStatus.supported when rom.achievementCount == 0 =>
        StatusChoice.matchedNoSet,
      RomStatus.supported => StatusChoice.matched,
      RomStatus.unsupported || RomStatus.localOnly => StatusChoice.notOnRa,
      RomStatus.notFetched || RomStatus.checking => StatusChoice.notFetched,
      RomStatus.error || RomStatus.unsupportedFormat => StatusChoice.error,
    };

/// Where [rom] stands on its set, or null when there is no progress to judge:
/// never fetched, never synced, a set with no achievements, or a file none can
/// be earned with.
ProgressState? progressStateOf(RomResult rom) {
  if (rom.wrongVersion) return null;
  final earned = rom.earnedAchievements;
  final total = rom.achievementCount;
  if (earned == null || total == null || total == 0) return null;
  if (earned >= total) return ProgressState.mastered;
  if (earned == 0) return ProgressState.notStarted;
  return achievementFraction(earned, total) >= kNearMasteryRatio
      ? ProgressState.nearComplete
      : ProgressState.started;
}

/// A game's genres. RA keeps several in one comma-separated field
/// ("2D Platforming, Metroidvania"); each one is its own filter option.
Set<String> genresOf(RomResult rom) => {
      for (final g in (rom.genre ?? '').split(','))
        if (g.trim().isNotEmpty) g.trim(),
    };

/// Distinct genres present in [roms], sorted. Shared by the folder and
/// playlist views' filter panels.
List<String> availableGenres(List<RomResult> roms) {
  final set = <String>{for (final r in roms) ...genresOf(r)};
  return set.toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
}

/// Filename-derived filter labels (regions + tag chips) present in [roms],
/// case-insensitively sorted.
List<String> availableTags(List<RomResult> roms) {
  final set = <String>{for (final r in roms) ...romFilterLabels(r.fileName)};
  return set.toList()
    ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
}

/// The subset of [roms] passing [filter], resolving each rom's playlist
/// membership through [membership] (see [playlistMembership]).
List<RomResult> visibleRoms(List<RomResult> roms, RomFilter filter,
    Map<String, Set<String>> membership) {
  return roms.where((r) {
    final key = memberKeyFor(gameId: r.gameId, version: r.version, filePath: r.filePath);
    return filter.matches(r, playlistIdsForRom: membership[key] ?? const {});
  }).toList();
}

/// How many games each filter option would show. An option's count ignores
/// the choices made in its own section and honours every other one, so a
/// ticked status still shows what its neighbours would add.
typedef FilterCounts = ({
  Map<StatusChoice, int> statuses,
  Map<ProgressState, int> progress,
  Map<String, int> genres,
  Map<String, int> tags,
  Map<String, int> playlists,
});

/// No counts at all, every option reads 0.
const FilterCounts noFilterCounts =
    (statuses: {}, progress: {}, genres: {}, tags: {}, playlists: {});

FilterCounts filterCounts(List<RomResult> roms, RomFilter filter,
    Map<String, Set<String>> membership) {
  // Counts listing entries, not files: a multi-disc set or a Switch title is
  // one game, so an option's number matches the rows picking it would show.
  Map<K, int> count<K>(RomFilter without, Iterable<K> Function(RomResult) keys) {
    final paths = <K, List<String>>{};
    for (final r in visibleRoms(roms, without, membership)) {
      for (final k in keys(r)) {
        paths.putIfAbsent(k, () => []).add(r.filePath);
      }
    }
    return paths.map((k, v) => MapEntry(k, gameCount(v)));
  }

  return (
    statuses: count(filter.copyWith(statuses: const {}),
        (r) => [statusChoiceOf(r)]),
    progress: count(filter.copyWith(progressStates: const {}),
        (r) => [?progressStateOf(r)]),
    genres: count(filter.copyWith(genres: const {}), genresOf),
    tags: count(filter.copyWith(tags: const {}),
        (r) => romFilterLabels(r.fileName)),
    playlists: count(
        filter.copyWith(includePlaylistIds: const {}, excludePlaylistIds: const {}),
        (r) => membership[memberKeyFor(gameId: r.gameId, version: r.version, filePath: r.filePath)] ??
            const <String>{}),
  );
}

/// Sorts [roms] for the folder list, returning a new list. [hot] overrides
/// [sort] and [ascending], ranking by casual player count (most popular first).
/// Null keys always sink to the bottom regardless of direction.
List<RomResult> sortRoms(
  List<RomResult> roms, {
  required FolderSort sort,
  required bool ascending,
  required bool hot,
}) {
  final list = [...roms];
  if (hot) {
    list.sort((a, b) =>
        (b.numPlayersCasual ?? 0).compareTo(a.numPlayersCasual ?? 0));
    return list;
  }
  final dir = ascending ? 1 : -1;
  switch (sort) {
    case FolderSort.alphabetical:
      list.sort((a, b) =>
          dir * a.fileName.toLowerCase().compareTo(b.fileName.toLowerCase()));
    case FolderSort.achievementCount:
      list.sort(
          (a, b) => _nullsLast(a.achievementCount, b.achievementCount, dir));
    case FolderSort.progress:
      double? ratio(RomResult r) => (r.achievementCount ?? 0) > 0
          ? (r.earnedAchievements ?? 0) / r.achievementCount!
          : null;
      list.sort((a, b) => _nullsLast(ratio(a), ratio(b), dir));
    case FolderSort.lastPlayed:
      list.sort((a, b) => _nullsLast(a.lastPlayed, b.lastPlayed, dir));
    case FolderSort.leastPlayed:
      double? score(RomResult r) => leastPlayedScore(
            players: r.numPlayersCasual ?? 0,
            setCreated: r.setCreated,
          );
      list.sort((a, b) => _nullsLast(score(a), score(b), dir));
  }
  return list;
}

int _nullsLast<T extends Comparable<Object>>(T? a, T? b, int dir) {
  if (a == null && b == null) return 0;
  if (a == null) return 1;
  if (b == null) return -1;
  return dir * a.compareTo(b);
}

/// Immutable description of the active ROM-list filter. All set criteria are
/// combined with AND; an all-default filter passes everything.
class RomFilter {
  final String text;
  final Set<String> genres;
  final Set<StatusChoice> statuses;
  final bool onlyDuplicates;
  final Set<String> includePlaylistIds;
  final Set<String> excludePlaylistIds;
  final Set<ProgressState> progressStates;

  // Filename-derived labels (regions + tag chips like Japan / ENG / HACK). A ROM
  // passes if it carries any selected label.
  final Set<String> tags;

  const RomFilter({
    this.text = '',
    this.genres = const {},
    this.statuses = const {},
    this.onlyDuplicates = false,
    this.includePlaylistIds = const {},
    this.excludePlaylistIds = const {},
    this.progressStates = const {},
    this.tags = const {},
  });

  /// Ticked panel choices (status, progress, genre, tag, playlist), for the
  /// badge on the panel toggle. Search text and Duplicates have their own
  /// controls in the toolbar.
  int get activeCount =>
      statuses.length +
      progressStates.length +
      genres.length +
      tags.length +
      includePlaylistIds.length +
      excludePlaylistIds.length;

  RomFilter copyWith({
    String? text,
    Set<String>? genres,
    Set<StatusChoice>? statuses,
    bool? onlyDuplicates,
    Set<String>? includePlaylistIds,
    Set<String>? excludePlaylistIds,
    Set<ProgressState>? progressStates,
    Set<String>? tags,
  }) =>
      RomFilter(
        text: text ?? this.text,
        genres: genres ?? this.genres,
        statuses: statuses ?? this.statuses,
        onlyDuplicates: onlyDuplicates ?? this.onlyDuplicates,
        includePlaylistIds: includePlaylistIds ?? this.includePlaylistIds,
        excludePlaylistIds: excludePlaylistIds ?? this.excludePlaylistIds,
        progressStates: progressStates ?? this.progressStates,
        tags: tags ?? this.tags,
      );

  bool matches(RomResult rom, {required Set<String> playlistIdsForRom}) {
    if (text.isNotEmpty) {
      final needle = text.toLowerCase();
      final hay = '${rom.fileName} ${rom.gameTitle ?? ''}'.toLowerCase();
      if (!hay.contains(needle)) return false;
    }
    if (genres.isNotEmpty && !genresOf(rom).any(genres.contains)) return false;
    if (statuses.isNotEmpty && !statuses.contains(statusChoiceOf(rom))) {
      return false;
    }
    if (onlyDuplicates && rom.duplicateGroupId == null) return false;
    for (final id in includePlaylistIds) {
      if (!playlistIdsForRom.contains(id)) return false;
    }
    for (final id in excludePlaylistIds) {
      if (playlistIdsForRom.contains(id)) return false;
    }
    // A game with no progress to judge belongs in no progress chip (letting it
    // through listed unfetched games under "Mastered").
    if (progressStates.isNotEmpty &&
        !progressStates.contains(progressStateOf(rom))) {
      return false;
    }
    if (tags.isNotEmpty &&
        romFilterLabels(rom.fileName).intersection(tags).isEmpty) {
      return false;
    }
    return true;
  }
}
