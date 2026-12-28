import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/services/achievement_stats.dart';
import 'package:rarm/services/ra_service.dart';

Achievement _a(int order, {bool earned = false, int points = 5}) => Achievement(
  id: order,
  title: 'Ach $order',
  description: '',
  points: points,
  badgeName: '$order',
  displayOrder: order,
  numAwarded: 0,
  dateEarned: earned ? DateTime(2026, 1, order) : null,
);

void main() {
  group('previewAchievements', () {
    test('earned come first, in display order, and the rest is counted', () {
      // 76 in the set, 44 earned: the board's numbers.
      final list = [
        // Locked ones lead in display order, so the sort has to move them.
        for (var i = 0; i < 76; i++) _a(i, earned: i >= 32),
      ];
      final p = previewAchievements(list);
      expect(p.shown, hasLength(kAchievementPreview));
      expect(p.shown.every((a) => a.isEarned), isTrue);
      expect(
        p.shown.map((a) => a.displayOrder),
        orderedEquals([...p.shown.map((a) => a.displayOrder)]..sort()),
      );
      expect(p.earnedShown, kAchievementPreview);
      expect(p.earnedHidden, 44 - kAchievementPreview);
      expect(p.lockedHidden, 76 - 44);
      expect(p.truncated, isTrue);
    });

    test('fewer earned than the limit fills up with locked ones', () {
      final list = [for (var i = 0; i < 30; i++) _a(i, earned: i < 3)];
      final p = previewAchievements(list);
      expect(p.earnedShown, 3);
      expect(p.earnedHidden, 0);
      expect(p.lockedHidden, 30 - kAchievementPreview);
      expect(p.shown.take(3).every((a) => a.isEarned), isTrue);
    });

    test('a set at or under the limit is shown whole, nothing earned', () {
      final list = [for (var i = 0; i < kAchievementPreview; i++) _a(i)];
      final p = previewAchievements(list);
      expect(p.shown, hasLength(kAchievementPreview));
      expect(p.truncated, isFalse);
      expect(p.earnedShown, 0);
      expect(p.lockedHidden, 0);
    });
  });

  group('pointsEarned', () {
    test('sums the earned points against the whole set', () {
      final r = pointsEarned([
        _a(1, earned: true, points: 10),
        _a(2, points: 25),
        _a(3, earned: true, points: 5),
      ]);
      expect(r.earned, 15);
      expect(r.total, 40);
    });

    test('an empty list is zero of zero', () {
      expect(pointsEarned(const []), (earned: 0, total: 0));
    });
  });

  group('earnedPercent', () {
    test('rounds the share of players', () {
      expect(earnedPercent(6187, 22698), 27);
    });

    test('no player count gives no percent', () {
      expect(earnedPercent(10, null), isNull);
      expect(earnedPercent(10, 0), isNull);
    });
  });

  group('parseReleaseDate', () {
    test('reads RA and gamelist.xml date shapes', () {
      expect(parseReleaseDate('1998-09-12'), DateTime(1998, 9, 12));
      expect(parseReleaseDate('19980912T000000'), DateTime(1998, 9, 12));
    });

    test('free text and empty values give null', () {
      expect(parseReleaseDate('Fall 1998'), isNull);
      expect(parseReleaseDate(''), isNull);
      expect(parseReleaseDate(null), isNull);
    });
  });

  group('releaseYear', () {
    test('comes from a date or a bare year in free text', () {
      expect(releaseYear('1998-09-12'), 1998);
      expect(releaseYear('Fall 1998'), 1998);
      expect(releaseYear('soon'), isNull);
      expect(releaseYear(null), isNull);
    });
  });
}
