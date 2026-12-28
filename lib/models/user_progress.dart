import '../services/ra_service.dart' show Achievement, RaAward, raAwardByName, raDate;

/// A user's achievement progress for one game. Persisted inside a system file
/// (see [GameEntry]); also returned live from the RA API.
class UserProgress {
  final int gameId;
  final int earnedAchievements;
  final int earnedHardcore;
  final DateTime? lastPlayed;
  // Highest RA award (beaten/completed/mastered) and when it was earned.
  final RaAward highestAward;
  final DateTime? highestAwardDate;
  final List<Achievement> achievements;

  UserProgress({
    required this.gameId,
    required this.earnedAchievements,
    required this.earnedHardcore,
    this.lastPlayed,
    this.highestAward = RaAward.none,
    this.highestAwardDate,
    this.achievements = const [],
  });

  /// This progress, keeping the [known] award date when the award is still
  /// there but this answer carries no date for it. A refresh must not blank it.
  UserProgress keepingAwardDate(DateTime? known) =>
      highestAwardDate != null || highestAward == RaAward.none || known == null
          ? this
          : UserProgress(
              gameId: gameId,
              earnedAchievements: earnedAchievements,
              earnedHardcore: earnedHardcore,
              lastPlayed: lastPlayed,
              highestAward: highestAward,
              highestAwardDate: known,
              achievements: achievements,
            );

  factory UserProgress.fromJson(Map<String, dynamic> j) => UserProgress(
        gameId: (j['gameId'] as num?)?.toInt() ?? 0,
        earnedAchievements: (j['earnedAchievements'] as num?)?.toInt() ?? 0,
        earnedHardcore: (j['earnedHardcore'] as num?)?.toInt() ?? 0,
        lastPlayed: raDate(j['lastPlayed']),
        highestAward: raAwardByName(j['highestAward'] as String?),
        highestAwardDate: raDate(j['highestAwardDate']),
        achievements: (j['achievements'] as List<dynamic>?)
                ?.map((e) => Achievement.fromJson(e as Map<String, dynamic>))
                .toList() ??
            [],
      );

  Map<String, dynamic> toJson() => {
        'gameId': gameId,
        'earnedAchievements': earnedAchievements,
        'earnedHardcore': earnedHardcore,
        'lastPlayed': lastPlayed?.toIso8601String(),
        'highestAward': highestAward.name,
        'highestAwardDate': highestAwardDate?.toIso8601String(),
        'achievements': achievements.map((a) => a.toJson()).toList(),
      };
}
