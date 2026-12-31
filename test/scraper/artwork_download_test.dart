import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/models/game_entry.dart';
import 'package:rarm/models/scraped_game.dart';
import 'package:rarm/models/system_data.dart';
import 'package:rarm/services/library.dart';
import 'package:rarm/services/log_service.dart';
import 'package:rarm/services/scan_progress.dart';
import 'package:rarm/services/scan_run.dart';
import 'package:rarm/services/scraper/artwork_download.dart';
import 'package:rarm/services/scraper/artwork_site.dart';
import 'package:rarm/services/scraper/scraped_store.dart';
import 'package:rarm/services/scraper/thegamesdb.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('titleKey ignores how a title is written, not what it says', () {
    expect(titleKey('Racer, The - Night Run'), titleKey('The Racer: Night Run'));
    expect(titleKey('Pokéracer & Co.'), titleKey('pokeracer and co'));
    expect(titleKey('Theme Racer'), isNot(titleKey('me Racer')));
    expect(titleKey('Racer'), isNot(titleKey('Racer 2')));
    expect(titleKey('レーサー'), isNotEmpty);
    expect(titleKey('Racer - Nintendo Switch 2 Edition'), titleKey('Racer'));
  });

  late Directory tmp;
  late Library library;
  late ScrapedStore store;
  late List<Uri> asked;
  late int left;

  /// What the fake site has: title -> (id, has a cover).
  late Map<String, (int, bool)> site;
  http.Response? Function(Uri)? override;

  http.Response json(Object body, [int status = 200]) =>
      http.Response(jsonEncode(body), status,
          headers: {'content-type': 'application/json; charset=utf-8'});

  Future<http.Response> answer(http.Request r) async {
    asked.add(r.url);
    final other = override?.call(r.url);
    if (other != null) return other;
    final allowance = {
      'remaining_monthly_allowance': left,
      'extra_allowance': 0,
      'allowance_refresh_timer': 86400 * 3,
    };
    if (r.url.host == 'cdn.example') {
      return http.Response.bytes([1, 2, 3], 200,
          headers: {'content-type': 'image/jpeg'});
    }
    switch (r.url.path) {
      case '/v1/API/Limit':
        return json(allowance);
      case '/v1/Genres':
        return json({
          ...allowance,
          'data': {
            'genres': {
              '4': {'id': 4, 'name': 'Racing'}
            }
          }
        });
      case '/v1.1/Games/ByGameName':
        left--;
        final name = r.url.queryParameters['name']!;
        final hits = {
          for (final e in site.entries)
            if (e.key.contains(name)) e.key: e.value,
        };
        return json({
          ...allowance,
          'data': {
            'games': [
              for (final e in hits.entries)
                {
                  'id': e.value.$1,
                  'game_title': e.key,
                  'overview': 'Cars.',
                  'release_date': '1994-05-06',
                  'players': 2,
                  'genres': [4],
                  'developers': null,
                }
            ]
          },
          'include': {
            'boxart': {
              'base_url': {'medium': 'https://cdn.example/medium/'},
              // The site's own shape for "none": a list, not a map.
              'data': hits.values.any((v) => v.$2)
                  ? {
                      for (final v in hits.values)
                        if (v.$2)
                          '${v.$1}': [
                            {'side': 'back', 'filename': 'back/${v.$1}.jpg'},
                            {'side': 'front', 'filename': 'front/${v.$1}.jpg'},
                          ]
                    }
                  : <Object>[],
            }
          },
        });
    }
    return http.Response('', 404);
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    tmp = Directory.systemTemp.createTempSync('artwork_download');
    library = Library(baseDir: tmp);
    store = ScrapedStore(baseDir: tmp);
    asked = [];
    left = 50;
    site = {'Racer': (7, true), 'Racer 2': (8, true), 'Bare': (9, false)};
    override = null;
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  ArtworkDownloads downloads({String key = 'k3y'}) => ArtworkDownloads(
        baseDir: tmp,
        library: library,
        store: store,
        theGamesDb: TheGamesDb(
            client: MockClient(answer), key: key, minGap: Duration.zero),
      );

  Future<String> system(String name, int consoleId, List<String> files) async {
    final dir = p.join(tmp.path, name);
    await library.save(SystemData(
      systemId: '',
      systemPath: dir,
      dismissedDuplicatePairs: <String>{},
      consoleId: consoleId,
      games: [for (final f in files) GameEntry.unscanned(p.join(dir, f))],
    ));
    return dir;
  }

  int searches() => asked.where((u) => u.path.endsWith('ByGameName')).length;

  test('counts one game per listing entry, on consoles the site covers',
      () async {
    await system('ps1', 12, ['Racer (Disc 1).chd', 'Racer (Disc 2).chd']);
    await system('switch', -1, [
      'Racer [0100000000010000][v0].nsp',
      'Racer [0100000000010800][v65536].nsp',
    ]);
    final snes = await system('snes', 3, ['Bare.sfc', 'Racer 2 (USA).sfc']);
    await system('arcade', 27, ['rcr2.zip']);
    await store.putAll({
      'es-de': [
        ScrapedGame.untitled(p.join(snes, 'Bare.sfc'),
            images: {'boxart': 'x.png'})
      ]
    });

    final missing = await downloads().missing();
    expect([for (final g in missing) (g.title, g.consoleId, g.romPaths.length)],
        unorderedEquals([('Racer', 12, 2), ('Racer', -1, 2), ('Racer 2', 3, 1)]));
  });

  test('stores cover and details for every file of a game, on one lookup',
      () async {
    final dir = await system(
        'ps1', 12, ['Racer (Disc 1).chd', 'Racer (Disc 2).chd']);
    final d = downloads();
    final result = await d.download(await d.missing());

    expect((result.covers, result.notFound, result.left), (1, 0, 0));
    expect(result.stops, isEmpty);
    expect(searches(), 1);
    final search = asked.first.queryParameters;
    expect(search['filter[platform]'], '10');
    for (final disc in [1, 2]) {
      final game = store.get(p.join(dir, 'Racer (Disc $disc).chd'))!;
      expect((game.title, game.genre, game.releaseDate, game.players),
          ('Racer', 'Racing', '1994-05-06', '2'));
      expect(File(game.thumbPath!).readAsBytesSync(), [1, 2, 3]);
    }
    expect(asked.last.path, contains('front'));
    expect(await d.missing(), isEmpty);
    expect(ScanRun.busy, isFalse);
  });

  test('a game, its update and a second copy take one lookup', () async {
    await system('3ds', 62, [
      'Racer (EUR) decrypted.cci',
      'Racer Update v1.2 (USA) decrypted.cia',
      'Racer (Japan).cci',
    ]);
    final d = downloads();
    final result = await d.download(await d.missing());
    expect((result.covers, searches()), (3, 1));
    expect(await d.missing(), isEmpty);
  });

  test('asks in the form the site can find', () async {
    await system('wii', 19, ['Racer, The - Night Run (USA).rvz']);
    await system('switch', -1, ['Racer™ 4꞉ Dawn [0100000000010000][v0].nsp']);
    site = {'The Racer: Night Run': (3, true), 'Racer 4: Dawn': (4, true)};
    final d = downloads();
    expect((await d.download(await d.missing())).covers, 2);
  });

  test('a game with only downloaded details survives a restart with the rest',
      () async {
    final dir = await system('snes', 3, ['Racer.sfc', 'Other.sfc']);
    final d = downloads();
    await d.download([(await d.missing()).firstWhere((g) => g.title == 'Racer')]);
    await store.putAll({
      'es-de': [ScrapedGame(romPath: p.join(dir, 'Other.sfc'), title: 'Other')]
    });

    final again = ScrapedStore(baseDir: tmp);
    await again.load();
    expect(again.get(p.join(dir, 'Racer.sfc'))?.title, 'Racer');
    expect(again.get(p.join(dir, 'Other.sfc'))?.title, 'Other');
  });

  test("the user's own artwork wins over a download", () async {
    final dir = await system('snes', 3, ['Racer.sfc']);
    final d = downloads();
    await d.download(await d.missing());
    final rom = p.join(dir, 'Racer.sfc');
    await store.putAll({
      'es-de': [ScrapedGame(romPath: rom, title: 'Mine', images: {'boxart': 'mine.png'})]
    });
    expect(store.get(rom)!.title, 'Mine');
    expect(store.get(rom)!.thumbPath, 'mine.png');
    expect(store.get(rom)!.desc, 'Cars.');
  });

  test('near matches and games with no cover are remembered as tried',
      () async {
    // "Rac" finds both racers, and is neither.
    await system('snes', 3, ['Rac.sfc', 'Bare.sfc']);
    final d = downloads();
    final result = await d.download(await d.missing());
    expect((result.covers, result.notFound), (0, 2));

    final later = await downloads().missing();
    expect(later.map((g) => g.tried), [true, true]);
    await d.markOffered(later);
    expect((await downloads().missing()).map((g) => g.offered), [true, true]);
  });

  test('stops at the limit and keeps what it has', () async {
    await system('snes', 3, ['Racer.sfc', 'Racer 2.sfc', 'Bare.sfc']);
    override = (url) => searches() > 1 && url.path.endsWith('ByGameName')
        ? json({
            'code': 403,
            'status': 'This API key has reached its monthly allowance.',
            'remaining_monthly_allowance': 0,
          }, 403)
        : null;
    final d = downloads();
    final result = await d.download(await d.missing());
    expect((result.covers, result.left, result.stops[TheGamesDb.siteId]),
        (1, 2, LookupStop.limitReached));
    expect(d.theGamesDb.lookupsLeft, 0);
    expect((await d.missing()).where((g) => g.tried), isEmpty);
  });

  test('a refused key, and no key at all', () async {
    await system('snes', 3, ['Racer.sfc']);
    override = (_) => json({
          'code': 403,
          'status': 'Invalid API key was provided.',
          'remaining_monthly_allowance': 0,
          'allowance_refresh_timer': 0,
        }, 403);
    final d = downloads();
    expect((await d.download(await d.missing())).stops[TheGamesDb.siteId], LookupStop.keyRefused);

    asked.clear();
    final none = downloads(key: '');
    expect((await none.download(await none.missing())).stops[TheGamesDb.siteId],
        LookupStop.keyRefused);
    expect(asked, isEmpty);
  });

  test('a lost connection stops the run and never logs the key', () async {
    await system('snes', 3, ['Racer.sfc', 'Racer 2.sfc']);
    override = (url) => throw http.ClientException('refused', url);
    LogService.clear();
    final d = downloads();
    final result = await d.download(await d.missing());
    expect((result.stops[TheGamesDb.siteId], result.left), (LookupStop.unreachable, 2));
    expect(LogService.entries, isNotEmpty);
    expect(LogService.entries.map((e) => e.message).join(), isNot(contains('k3y')));
  });

  test('Stop ends it after the game it is on', () async {
    await system('snes', 3, ['Racer.sfc', 'Racer 2.sfc']);
    override = (_) {
      ScanProgress.instance.requestCancel();
      return null;
    };
    final d = downloads();
    final result = await d.download(await d.missing());
    expect((result.covers, result.left), (1, 1));
    expect(result.stops, isEmpty);
  });
}
