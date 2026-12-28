import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/models/game_entry.dart';
import 'package:rarm/models/rom_result.dart';
import 'package:rarm/models/user_progress.dart';
import 'package:rarm/services/game_lookup.dart';
import 'package:rarm/services/ra_service.dart';
import 'package:rarm/services/rom_entry.dart';

// Every field set, so a field the save drops shows up as a JSON difference.
GameEntry _stored({int gameId = 7001}) => GameEntry(
      filePath: r'C:\roms\Genesis\Skyline Runner.md',
      fileName: 'Skyline Runner.md',
      fileSize: 524288,
      md5: 'abc123',
      gameId: gameId,
      matched: true,
      noMatch: false,
      lastScanned: DateTime.utc(2026, 1, 2, 3),
      hashConsoleId: 1,
      gameInfo: GameInfo(
        gameId: gameId,
        title: 'Skyline Runner',
        consoleName: 'Genesis/Mega Drive',
        consoleId: 1,
        achievementCount: 2,
        imageIcon: '/Images/1.png',
        imageBoxArt: '/Images/2.png',
        imageTitle: '/Images/3.png',
        imageIngame: '/Images/4.png',
        publisher: 'Made-up Pub',
        developer: 'Made-up Dev',
        genre: 'Platformer',
        released: '1992',
        setCreated: DateTime.utc(2020, 5, 6),
        setUpdated: DateTime.utc(2021, 7, 8),
        points: 30,
        numPlayersCasual: 120,
      ),
      progress: UserProgress(
        gameId: gameId,
        earnedAchievements: 1,
        earnedHardcore: 1,
        lastPlayed: DateTime.utc(2026, 2, 3),
        highestAward: RaAward.beatenHardcore,
        highestAwardDate: DateTime.utc(2026, 2, 4),
        achievements: [
          Achievement(
            id: 1,
            title: 'First Leap',
            description: 'Jump once',
            points: 10,
            badgeName: '0001',
            displayOrder: 1,
            numAwarded: 90,
            dateEarned: DateTime.utc(2026, 2, 3),
          ),
          Achievement(
            id: 2,
            title: 'Rooftop King',
            description: 'Finish stage 3',
            points: 20,
            badgeName: '0002',
            displayOrder: 2,
            numAwarded: 40,
          ),
        ],
      ),
    );

void main() {
  group('entryFromRom', () {
    // The contract: opening a folder and saving it again, with nothing changed,
    // must leave the stored entry exactly as it was. The row is a smaller view
    // of the entry, so anything it cannot carry (the achievement list, the scan
    // time) has to come from the stored copy. One fixture per shape a scan
    // writes, since romFromEntry fills the row differently for each.
    final shapes = {
      'matched with full info': _stored(),
      // fetch_run writes this when the detail call failed but the sweep worked.
      'matched with progress but no info': GameEntry(
        filePath: r'C:\roms\Genesis\Dusk Patrol.md',
        fileName: 'Dusk Patrol.md',
        fileSize: 1024,
        md5: 'def456',
        gameId: 7003,
        matched: true,
        noMatch: false,
        lastScanned: DateTime.utc(2026, 1, 2, 3),
        hashConsoleId: 1,
        gameInfo: null,
        progress: UserProgress(
          gameId: 7003,
          earnedAchievements: 4,
          earnedHardcore: 2,
          highestAward: RaAward.completed,
          highestAwardDate: DateTime.utc(2026, 3, 4),
        ),
      ),
      'confirmed no match': GameEntry(
        filePath: r'C:\roms\Genesis\Homebrew Demo.md',
        fileName: 'Homebrew Demo.md',
        fileSize: 2048,
        md5: '0a0b0c',
        gameId: null,
        matched: false,
        noMatch: true,
        lastScanned: DateTime.utc(2026, 1, 2, 3),
        hashConsoleId: 1,
        gameInfo: null,
        progress: null,
      ),
      'listed but never scanned': GameEntry.unscanned(
        p.join('roms', 'Genesis', 'Untouched.md'),
        fileSize: 4096,
        lastScanned: DateTime.utc(2026, 1, 2, 3),
      ),
    };
    for (final MapEntry(key: name, value: stored) in shapes.entries) {
      test('a row built from an entry saves back to the identical entry: $name',
          () {
        final row = romFromEntry(stored, consoleId: 1);

        expect(entryFromRom(row, stored).toJson(), stored.toJson());
      });
    }

    test('the stored achievement list is not carried onto a different game',
        () {
      final stored = _stored();
      final row = romFromEntry(stored, consoleId: 1)..gameId = 7002;

      expect(entryFromRom(row, stored).progress!.achievements, isEmpty);
    });

    test('a file with no stored entry is stamped as scanned now', () {
      final before = DateTime.now();
      final row = RomResult(filePath: r'C:\roms\Genesis\New.md', fileName: 'New.md');

      final entry = entryFromRom(row, null);

      expect(entry.lastScanned.isBefore(before), isFalse);
      expect(entry.gameInfo, isNull);
      expect(entry.progress, isNull);
    });

    // What the single-ROM refresh relies on: the row's fresh values win, and
    // only what the row cannot carry (the achievement list) comes from storage.
    test('a refreshed row wins over the stored values but keeps the list', () {
      final stored = _stored();
      final row = romFromEntry(stored, consoleId: 1)
        ..earnedAchievements = 2
        ..gameTitle = 'Skyline Runner (Rev 1)';

      final entry = entryFromRom(row, stored);

      expect(entry.progress!.earnedAchievements, 2);
      expect(entry.gameInfo!.title, 'Skyline Runner (Rev 1)');
      expect(entry.progress!.achievements, hasLength(2));
    });

    // RA sometimes answers with the award but no date for it.
    test('a row without an award date keeps the stored one', () {
      final stored = _stored();
      final row = romFromEntry(stored, consoleId: 1)..highestAwardDate = null;

      expect(entryFromRom(row, stored).progress!.highestAwardDate,
          stored.progress!.highestAwardDate);
    });

    // A re-fetch that finds no match leaves the row's old counts behind; none
    // of it may be saved against a file that has no game any more.
    test('a row that is no longer a match drops the stored info and progress',
        () {
      final stored = _stored();
      final row = romFromEntry(stored, consoleId: 1)
        ..status = RomStatus.unsupported
        ..gameId = null;

      final entry = entryFromRom(row, stored);

      expect(entry.noMatch, isTrue);
      expect(entry.gameInfo, isNull);
      expect(entry.progress, isNull);
    });

    // A re-fetch-all with no DolphinTool marks a still-matched disc row
    // unsupportedFormat; saving that row must not unmatch the stored game.
    for (final status in [
      RomStatus.checking,
      RomStatus.error,
      RomStatus.unsupportedFormat,
    ]) {
      test('a $status row leaves the stored entry as it was', () {
        final stored = _stored();
        final row = romFromEntry(stored, consoleId: 1)
          ..status = status
          ..fileSize = 999;

        final entry = entryFromRom(row, stored);

        expect(entry.toJson(), {...stored.toJson(), 'fileSize': 999});
      });
    }

    // A matched row whose detail fetch failed has only a placeholder title and
    // no achievement count; persisting it as real GameInfo would bake that in.
    test('a placeholder-only row does not persist GameInfo', () {
      final row = RomResult(filePath: r'C:\roms\Genesis\P.md', fileName: 'P.md')
        ..status = RomStatus.supported
        ..gameId = 9
        ..gameTitle = 'Game #9';

      expect(entryFromRom(row, null).gameInfo, isNull);
    });
  });
}
