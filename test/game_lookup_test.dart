import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/models/game_entry.dart';
import 'package:rarm/models/rom_result.dart';
import 'package:rarm/models/system_data.dart';
import 'package:rarm/models/user_progress.dart';
import 'package:rarm/services/game_lookup.dart';
import 'package:rarm/services/library.dart';
import 'package:rarm/services/ra_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

GameInfo _info() => GameInfo(
  gameId: 7,
  title: 'Racer',
  consoleName: 'Genesis',
  consoleId: 1,
  achievementCount: 24,
  imageIcon: '/Images/icon.png',
  imageBoxArt: '/Images/box.png',
  imageTitle: '/Images/title.png',
  imageIngame: '/Images/ingame.png',
  publisher: 'Sega',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('applyGameInfo', () {
    test("RA's blank images count as no artwork", () {
      final rom = RomResult(filePath: 'C:/g/a.md', fileName: 'a.md');
      applyGameInfo(
        rom,
        GameInfo(
          gameId: 7,
          title: 'Racer',
          consoleName: 'Genesis',
          achievementCount: 0,
          imageIcon: '/Images/000001.png',
          imageBoxArt: '/Images/000002.png',
          imageIngame: '/Images/000003.png',
        ),
      );
      expect(rom.imageIcon, isNull);
      expect(rom.imageBoxArt, isNull);
      expect(rom.heroArt, '/Images/000003.png');
    });

    test('copies fields including screenshots and sets supported', () {
      final rom = RomResult(
        filePath: 'C:/g/dashrunner.md',
        fileName: 'dashrunner.md',
      );
      applyGameInfo(rom, _info());
      expect(rom.status, RomStatus.supported);
      expect(rom.gameId, 7);
      expect(rom.gameTitle, 'Racer');
      expect(rom.imageBoxArt, '/Images/box.png');
      expect(rom.imageTitle, '/Images/title.png');
      expect(rom.imageIngame, '/Images/ingame.png');
    });

    test('null info marks the rom unsupported', () {
      final rom = RomResult(filePath: 'C:/g/x.md', fileName: 'x.md');
      applyGameInfo(rom, null);
      expect(rom.status, RomStatus.unsupported);
    });
  });

  group('romFromEntry', () {
    GameEntry entry({
      bool matched = false,
      bool noMatch = false,
      GameInfo? gameInfo,
      UserProgress? progress,
      int? hashConsoleId,
    }) => GameEntry(
      filePath: 'g/dashrunner.md',
      fileName: 'dashrunner.md',
      fileSize: 42,
      md5: 'abc',
      gameId: 7,
      matched: matched,
      noMatch: noMatch,
      lastScanned: DateTime(2026, 6, 1),
      gameInfo: gameInfo,
      progress: progress,
      hashConsoleId: hashConsoleId,
    );

    test('matched entry produces a fully populated supported rom', () {
      final rom = romFromEntry(
        entry(
          matched: true,
          gameInfo: _info(),
          hashConsoleId: 1,
          progress: UserProgress(
            gameId: 7,
            earnedAchievements: 3,
            earnedHardcore: 2,
            lastPlayed: DateTime(2026, 5, 5),
          ),
        ),
      );

      expect(rom.status, RomStatus.supported);
      expect(rom.fileSize, 42);
      expect(rom.md5Hash, 'abc');
      expect(rom.hashConsoleId, 1);
      expect(rom.gameId, 7);
      expect(rom.gameTitle, 'Racer');
      expect(rom.earnedAchievements, 3);
      expect(rom.earnedHardcore, 2);
      expect(rom.lastPlayed, DateTime(2026, 5, 5));
    });

    test('consoleName override wins over the gameInfo value', () {
      final rom = romFromEntry(
        entry(matched: true, gameInfo: _info()),
        consoleName: 'Mega Drive',
      );
      expect(rom.consoleName, 'Mega Drive');
    });

    test(
      'noMatch entry is unsupported when the hash console still applies',
      () {
        final rom = romFromEntry(
          entry(noMatch: true, hashConsoleId: 1),
          consoleId: 1,
        );
        expect(rom.status, RomStatus.unsupported);
      },
    );

    test(
      'noMatch hashed under a different console id falls back to notFetched',
      () {
        final rom = romFromEntry(
          entry(noMatch: true, hashConsoleId: 99),
          consoleId: 1,
        );
        expect(rom.status, RomStatus.notFetched);
      },
    );

    test('never-scanned entry on an RA console is notFetched', () {
      final rom = romFromEntry(entry(), consoleId: 1); // Genesis (RA-supported)
      expect(rom.status, RomStatus.notFetched);
    });

    test('unscanned entry on a display-only console is localOnly', () {
      final rom = romFromEntry(entry(), consoleId: -3); // PlayStation 3
      expect(rom.status, RomStatus.localOnly);
      expect(rom.consoleId, -3);
      expect(rom.consoleName, 'PlayStation 3');
    });

    test('unidentified folder (null console) is localOnly', () {
      final rom = romFromEntry(entry(), consoleName: 'My Folder');
      expect(rom.status, RomStatus.localOnly);
      expect(rom.consoleName, 'My Folder');
    });

    test('a display-only entry resolves localOnly', () {
      final e = GameEntry(
        filePath: 'ps3/racer.iso',
        fileName: 'racer.iso',
        fileSize: 1,
        md5: null,
        gameId: null,
        matched: false,
        noMatch: false,
        lastScanned: DateTime(2026, 7, 1),
        gameInfo: null,
        progress: null,
      );
      final rom = romFromEntry(e, consoleId: -3); // PS3
      expect(rom.status, RomStatus.localOnly);
      expect(rom.publisher, isNull);
    });

    test(
      'matched entry on a display-only console still resolves supported',
      () {
        final rom = romFromEntry(
          entry(matched: true, gameInfo: _info()),
          consoleId: -3,
        );
        expect(rom.status, RomStatus.supported);
      },
    );
  });

  group('romFromEntry matched without gameInfo', () {
    GameEntry matchedNoInfo() => GameEntry(
      filePath: 'C:/g/dashrunner.md',
      fileName: 'dashrunner.md',
      fileSize: 10,
      md5: 'abc',
      gameId: 42,
      matched: true,
      noMatch: false,
      lastScanned: DateTime(2026, 7, 1),
      gameInfo: null,
      progress: null,
      hashConsoleId: 1,
    );

    // The detail fetch failed but the hash matched. The row must still read as
    // supported, exactly as the live fetch loop rendered it, not as unscanned.
    test('reads as supported with a placeholder title', () {
      final rom = romFromEntry(matchedNoInfo(), consoleId: 1);

      expect(rom.status, RomStatus.supported);
      expect(rom.gameTitle, 'Game #42');
      expect(rom.gameId, 42);
    });

    // FolderView._romToGameInfo keys on this to decide the row carries no real
    // detail. If the placeholder ever gained a count, saving the folder would
    // persist "Game #42" as genuine GameInfo and every later scan would treat
    // the entry as resolved and reuse it, permanently.
    test('carries no achievement count, so it is never persisted as real', () {
      expect(
        romFromEntry(matchedNoInfo(), consoleId: 1).achievementCount,
        isNull,
      );
    });

    test('a matched entry with no gameId is not treated as supported', () {
      final entry = GameEntry(
        filePath: 'C:/g/x.md',
        fileName: 'x.md',
        fileSize: 10,
        md5: 'abc',
        gameId: null,
        matched: true,
        noMatch: false,
        lastScanned: DateTime(2026, 7, 1),
        gameInfo: null,
        progress: null,
        hashConsoleId: 1,
      );

      expect(romFromEntry(entry, consoleId: 1).status, RomStatus.notFetched);
    });
  });

  group('resolveRom', () {
    late Directory dataDir;
    late Directory sysDir;
    late Library lib;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      dataDir = Directory.systemTemp.createTempSync('gl_data');
      sysDir = Directory.systemTemp.createTempSync('gl_sys');
      lib = Library(baseDir: dataDir);
    });

    tearDown(() {
      dataDir.deleteSync(recursive: true);
      sysDir.deleteSync(recursive: true);
    });

    Future<void> seed(GameEntry entry) async {
      await lib.save(
        SystemData(
          systemId: '',
          systemPath: sysDir.path,
          games: [entry],
          dismissedDuplicatePairs: <String>{},
          consoleId: 1,
        ),
      );
    }

    GameEntry matchedEntry(String filePath) => GameEntry(
      filePath: filePath,
      fileName: p.basename(filePath),
      fileSize: null,
      md5: 'abc',
      gameId: 7,
      matched: true,
      noMatch: false,
      lastScanned: DateTime(2026, 6, 1),
      gameInfo: _info(),
      progress: null,
    );

    test('builds a RomResult for a matched file', () async {
      final filePath = p.join(sysDir.path, 'dashrunner.md');
      await seed(matchedEntry(filePath));

      final rom = await resolveRom(filePath, library: lib);

      expect(rom, isNotNull);
      expect(rom!.fileName, 'dashrunner.md');
      expect(rom.gameTitle, 'Racer');
      expect(rom.imageIngame, '/Images/ingame.png');
    });

    test('returns null when the file is in no scanned system', () async {
      final rom = await resolveRom(
        p.join(sysDir.path, 'unknown.md'),
        library: lib,
      );
      expect(rom, isNull);
    });

    test('returns null when the entry is not matched', () async {
      final filePath = p.join(sysDir.path, 'notes.txt');
      await seed(
        GameEntry(
          filePath: filePath,
          fileName: 'notes.txt',
          fileSize: null,
          md5: null,
          gameId: null,
          matched: false,
          noMatch: true,
          lastScanned: DateTime(2026, 6, 1),
          gameInfo: null,
          progress: null,
        ),
      );
      final rom = await resolveRom(filePath, library: lib);
      expect(rom, isNull);
    });
  });

  group('gameInfoFromCache', () {
    RaGameListEntry listed({int? consoleId}) => RaGameListEntry(
      gameId: 7,
      title: 'Racer',
      consoleId: consoleId,
      imageIcon: '/Images/icon.png',
      achievementCount: 24,
      points: 300,
      dateModified: DateTime(2026, 3, 4),
    );

    test(
      'carries what a library row draws and leaves the rest for the dialog',
      () {
        final info = gameInfoFromCache(listed(consoleId: 1));
        expect(info.title, 'Racer');
        expect(info.achievementCount, 24);
        expect(info.points, 300);
        expect(info.imageIcon, '/Images/icon.png');
        expect(info.setUpdated, DateTime(2026, 3, 4));
        // Fetched on demand by the detail dialog, not during a scan.
        expect(info.imageBoxArt, isNull);
        expect(info.imageIngame, isNull);
        expect(info.genre, isNull);
        expect(info.publisher, isNull);
      },
    );

    test('falls back to the folder console when the entry has none', () {
      final info = gameInfoFromCache(listed(), consoleId: 1);
      expect(info.consoleId, 1);
      expect(info.consoleName, isNotEmpty);
    });
  });

  group('saveGameDetail', () {
    late Directory dataDir;
    late Directory sysDir;
    late Library lib;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      dataDir = Directory.systemTemp.createTempSync('gl_save_data');
      sysDir = Directory.systemTemp.createTempSync('gl_save_sys');
      lib = Library(baseDir: dataDir);
    });

    tearDown(() {
      dataDir.deleteSync(recursive: true);
      sysDir.deleteSync(recursive: true);
    });

    // What a scan leaves behind: named off the cached console list, with no
    // box art and no achievement list.
    Future<String> seedDeferred({bool matched = true}) async {
      final filePath = p.join(sysDir.path, 'dashrunner.md');
      await lib.save(
        SystemData(
          systemId: '',
          systemPath: sysDir.path,
          games: [
            GameEntry(
              filePath: filePath,
              fileName: 'dashrunner.md',
              fileSize: 42,
              md5: 'abc',
              gameId: matched ? 7 : null,
              matched: matched,
              noMatch: !matched,
              lastScanned: DateTime(2026, 6, 1),
              gameInfo: GameInfo(
                gameId: 7,
                title: 'Racer',
                consoleName: 'Genesis',
                consoleId: 1,
                achievementCount: 24,
              ),
              progress: null,
            ),
          ],
          dismissedDuplicatePairs: <String>{},
          consoleId: 1,
        ),
      );
      return filePath;
    }

    UserProgress progress() =>
        UserProgress(gameId: 7, earnedAchievements: 5, earnedHardcore: 2);

    test('persists the detail so the next open reads it off disk', () async {
      final filePath = await seedDeferred();

      await saveGameDetail(
        filePath,
        info: _info(),
        progress: progress(),
        library: lib,
      );

      final stored = (await Library(
        baseDir: dataDir,
      ).load(sysDir.path)).games.single;
      expect(stored.gameInfo!.imageBoxArt, '/Images/box.png');
      expect(stored.gameInfo!.imageIngame, '/Images/ingame.png');
      expect(stored.gameInfo!.publisher, 'Sega');
      expect(stored.progress!.earnedAchievements, 5);
    });

    test('is a no-op for a file in no scanned system', () async {
      await seedDeferred();
      // Must not throw, and must not touch the stored entry.
      await saveGameDetail(
        p.join(dataDir.path, 'elsewhere.md'),
        info: _info(),
        progress: progress(),
        library: lib,
      );
      expect(
        (await lib.load(sysDir.path)).games.single.gameInfo!.imageBoxArt,
        isNull,
      );
    });

    test('is a no-op for an unmatched entry', () async {
      final filePath = await seedDeferred(matched: false);
      await saveGameDetail(
        filePath,
        info: _info(),
        progress: progress(),
        library: lib,
      );
      expect((await lib.load(sysDir.path)).games.single.progress, isNull);
    });

    group('refreshGameDetail', () {
      test('applies the live detail to the rom and persists it', () async {
        final filePath = await seedDeferred();
        final rom = RomResult(filePath: filePath, fileName: 'dashrunner.md')
          ..status = RomStatus.supported
          ..gameId = 7;
        final ra = _FakeRa();

        final ok = await refreshGameDetail(rom, library: lib, service: ra);

        expect(ok, isTrue);
        expect(ra.fetched, [7]);
        expect(rom.boxArt, '/Images/box.png');
        expect(rom.earnedAchievements, 5);
        final stored = (await Library(
          baseDir: dataDir,
        ).load(sysDir.path)).games.single;
        expect(stored.gameInfo!.imageBoxArt, '/Images/box.png');
      });

      final awarded = DateTime.utc(2026, 9, 27, 22, 51, 16);

      // Refreshes a stored beaten game with an answer that carries no date.
      Future<(RomResult, UserProgress)> refreshBeaten(RaAward fresh) async {
        final filePath = await seedDeferred();
        await saveGameDetail(
          filePath,
          info: _info(),
          progress: UserProgress(
            gameId: 7,
            earnedAchievements: 5,
            earnedHardcore: 2,
            highestAward: RaAward.beatenHardcore,
            highestAwardDate: awarded,
          ),
          library: lib,
        );
        final rom = (await resolveRom(filePath, library: lib))!;

        await refreshGameDetail(
          rom,
          library: lib,
          service: _FakeRa()..award = fresh,
        );

        final stored = (await Library(
          baseDir: dataDir,
        ).load(sysDir.path)).games.single;
        return (rom, stored.progress!);
      }

      test('keeps a known award date the fresh answer lacks', () async {
        final (rom, stored) = await refreshBeaten(RaAward.beatenHardcore);

        expect(rom.highestAwardDate, awarded);
        expect(stored.highestAwardDate, awarded);
      });

      test('drops the date along with a revoked award', () async {
        final (rom, stored) = await refreshBeaten(RaAward.none);

        expect(rom.highestAwardDate, isNull);
        expect(stored.highestAwardDate, isNull);
      });

      test('makes no call for an unmatched rom', () async {
        final rom = RomResult(filePath: 'x.md', fileName: 'x.md')
          ..status = RomStatus.unsupported;
        final ra = _FakeRa();

        expect(
          await refreshGameDetail(rom, library: lib, service: ra),
          isFalse,
        );
        expect(ra.fetched, isEmpty);
      });

      test(
        'a failed call leaves the rom untouched and reports false',
        () async {
          final rom = RomResult(filePath: 'x.md', fileName: 'x.md')
            ..status = RomStatus.supported
            ..gameId = 7;
          final ra = _FakeRa()..throwDetail = true;

          expect(
            await refreshGameDetail(rom, library: lib, service: ra),
            isFalse,
          );
          expect(rom.boxArt, isNull);
        },
      );
    });
  });
}

class _FakeRa extends RaService {
  _FakeRa() : super(username: 'u', apiKey: 'k');

  final fetched = <int>[];
  bool throwDetail = false;
  RaAward award = RaAward.none;

  @override
  Future<(GameInfo, UserProgress)> getGameInfoAndUserProgress(
    int gameId,
  ) async {
    fetched.add(gameId);
    if (throwDetail) throw Exception('network down');
    return (
      _info(),
      UserProgress(
        gameId: gameId,
        earnedAchievements: 5,
        earnedHardcore: 2,
        highestAward: award,
      ),
    );
  }
}
