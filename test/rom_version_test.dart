import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/models/fetch_plan.dart';
import 'package:rarm/models/game_entry.dart';
import 'package:rarm/models/rom_version.dart';
import 'package:rarm/models/system_data.dart';
import 'package:rarm/services/duplicate_finder.dart';
import 'package:rarm/services/fetch_run.dart';
import 'package:rarm/services/game_lookup.dart';
import 'package:rarm/services/home_index_builder.dart';
import 'package:rarm/services/incremental_scan.dart';
import 'package:rarm/services/library.dart';
import 'package:rarm/services/member_key.dart';
import 'package:rarm/services/ra_cache.dart';
import 'package:rarm/services/ra_service.dart';
import 'package:rarm/services/rom_entry.dart';
import 'package:rarm/services/rom_filter.dart';
import 'package:rarm/services/scan_health.dart';
import 'package:rarm/services/scan_run.dart';
import 'package:rarm/models/user_progress.dart';
import 'package:rarm/widgets/rom_badges.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _info = GameInfo(
  gameId: 42,
  title: 'Star Courier',
  consoleName: 'Genesis',
  consoleId: 1,
  achievementCount: 45,
);

/// Answers the hash lookup with [id]; null throws like a dead connection.
class _FakeRa extends RaService {
  _FakeRa(this.id) : super(username: 'u', apiKey: 'k');
  int? id;
  bool offline = false;
  final asked = <int>[];

  @override
  Future<int?> getGameIdByHash(String md5Hash) async {
    if (offline) throw Exception('no network');
    return id;
  }

  @override
  Future<(GameInfo, UserProgress)> getGameInfoAndUserProgress(
    int gameId,
  ) async {
    asked.add(gameId);
    return (
      _info,
      UserProgress(gameId: gameId, earnedAchievements: 5, earnedHardcore: 0),
    );
  }
}

GameEntry _entry({
  int gameId = 42,
  RomVersion version = RomVersion.wrong,
  bool info = true,
  String path = 'md/courier.bin',
}) => GameEntry(
  filePath: path,
  fileName: p.basename(path),
  fileSize: 10,
  md5: 'abc',
  gameId: gameId,
  matched: true,
  noMatch: false,
  lastScanned: DateTime(2026),
  gameInfo: info ? _info : null,
  progress: UserProgress(
    gameId: gameId,
    earnedAchievements: 5,
    earnedHardcore: 0,
  ),
  hashConsoleId: 1,
  version: version,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('splitGameId', () {
    // RA's own offsets; a change there must break this test.
    test('reads the version and the real id', () {
      expect(splitGameId(42), (42, RomVersion.supported));
      expect(splitGameId(1000000042), (42, RomVersion.wrong));
      expect(splitGameId(1100000042), (42, RomVersion.untested));
      expect(splitGameId(1200000042), (42, RomVersion.needsPatch));
    });

    test('joinGameId is its inverse', () {
      for (final v in RomVersion.values) {
        expect(splitGameId(joinGameId(42, v)), (42, v));
      }
    });
  });

  group('stored entry', () {
    test('keeps its version through save, load and a RomResult', () {
      for (final v in RomVersion.values) {
        final back = GameEntry.fromJson(_entry(version: v).toJson());
        expect((back.gameId, back.version), (42, v));
        final again = entryFromRom(romFromEntry(back), back);
        expect((again.gameId, again.version), (42, v));
      }
    });

    test('from 0.1.0 is read as the real game and looked up again', () {
      final old = _entry(info: false).toJson()
        ..['gameId'] = 1100000042
        ..remove('version');
      final e = GameEntry.fromJson(old);
      expect((e.gameId, e.version), (42, RomVersion.untested));
      expect(isResolvedEntry(e, 1), isFalse);
      expect(folderUnchanged([e], {e.filePath: 10}), isFalse);
      expect(isResolvedEntry(_entry(), 1), isTrue);
    });
  });

  test('a file that can not earn is not counted as one that can', () {
    final data = SystemData(
      systemPath: 'md',
      systemId: 'md',
      dismissedDuplicatePairs: const {},
      consoleId: 1,
      games: [
        _entry(),
        _entry(version: RomVersion.supported, path: 'md/b.bin'),
      ],
    );
    final summary = buildSummary(
      data,
      systemId: 'md',
      name: 'Genesis',
      consoleId: 1,
    );
    expect((summary.gamesScanned, summary.gamesWithAchievements), (2, 1));
    expect(summary.matchedTitles, 1);

    final health = ScanHealth.fromIndex([
      summary,
    ], buildSearchRows(data, systemName: 'Genesis'));
    expect((health.supported, health.unsupported), (1, 1));
    expect(health.withProgress, 1);

    expect(progressStateOf(romFromEntry(_entry())), isNull);
  });

  test('a game without a set gets no version warning', () {
    final rom = romFromEntry(_entry());
    expect(rom.wrongVersion, isTrue);
    rom.achievementCount = 0;
    expect(rom.wrongVersion, isFalse);
    expect(romStatusText(rom), isNull);
  });

  test('trashing the wrong copy leaves the good one, both show as copies', () {
    String key(RomVersion v) =>
        memberKeyFor(gameId: 42, filePath: 'x', version: v);
    expect(RomVersion.values.map(key).toSet(), hasLength(4));
    // Lists saved by 0.1.0 hold these exact keys.
    expect(key(RomVersion.supported), 'ra:42');
    expect(key(RomVersion.wrong), 'ra:1000000042');

    final roms = [
      romFromEntry(_entry()),
      romFromEntry(_entry(version: RomVersion.supported, path: 'md/other.bin')),
    ];
    assignDuplicateGroups(roms);
    expect(roms[0].duplicateGroupId, isNotNull);
    expect(roms[0].duplicateGroupId, roms[1].duplicateGroupId);
  });

  group('with files', () {
    late Directory dir;
    late Library library;
    late String folder;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('rarm_version_');
      folder = p.join(dir.path, 'genesis');
      Directory(folder).createSync();
      File(p.join(folder, 'courier.bin')).writeAsStringSync('x');
      library = Library(baseDir: Directory(p.join(dir.path, 'data')));
    });
    tearDown(() => dir.deleteSync(recursive: true));

    Future<GameEntry> scan(_FakeRa ra) async {
      await runFolderFetch(
        folderPath: folder,
        consoleId: 1,
        plan: const FetchPlan(scope: FetchScope.all, match: true),
        extensions: const {'bin'},
        detailCache: {},
        run: ScanRun()..start(),
        library: library,
        raCache: RaCache(baseDir: Directory(p.join(dir.path, 'cache'))),
        service: ra,
        hash: (_) async => 'abc',
        lookupGameId: ra.getGameIdByHash,
        logContext: 'test',
      );
      return (await library.load(folder)).games.single;
    }

    test('a scan stores the real game and asks RA for its real id', () async {
      final ra = _FakeRa(1200000042);
      final e = await scan(ra);
      expect((e.gameId, e.version), (42, RomVersion.needsPatch));
      expect(e.gameInfo!.title, 'Star Courier');
      expect(ra.asked, [42]);
    });

    test('Check again stores a changed answer', () async {
      final ra = _FakeRa(1100000042);
      final rom = romFromEntry(await scan(ra));
      expect(rom.wrongVersion, isTrue);

      ra.offline = true;
      expect(
        await recheckRomVersion(rom, library: library, service: ra),
        false,
      );
      expect(rom.version, RomVersion.untested);

      ra.offline = false;
      ra.id = 42;
      expect(await recheckRomVersion(rom, library: library, service: ra), true);
      expect(rom.wrongVersion, isFalse);
      final stored = (await library.load(folder)).games.single;
      expect((stored.gameId, stored.version), (42, RomVersion.supported));
    });
  });
}
