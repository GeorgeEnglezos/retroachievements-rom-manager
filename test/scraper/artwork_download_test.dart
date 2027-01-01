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
import 'package:rarm/services/n3ds_files.dart';
import 'package:rarm/services/ra_service.dart';
import 'package:rarm/services/scan_progress.dart';
import 'package:rarm/services/scan_run.dart';
import 'package:rarm/services/scraper/art_choices.dart';
import 'package:rarm/services/scraper/artwork_download.dart';
import 'package:rarm/services/scraper/artwork_site.dart';
import 'package:rarm/services/scraper/scraped_store.dart';
import 'package:rarm/services/scraper/thegamesdb.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The games without a cover, and whether every site was asked for one.
extension _Covers on ArtworkDownloads {
  static const only = ArtChoices(kinds: {ArtKind.covers});
  Future<List<MissingArt>> uncovered() async => [
        for (final g in await missing())
          if (g.lacks.containsKey(ArtKind.covers)) g,
      ];
  bool tried(MissingArt g) => !isNew(g, ArtKind.covers, only);
}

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

    final missing = await downloads().uncovered();
    expect([for (final g in missing) (g.title, g.consoleId, g.romPaths.length)],
        unorderedEquals([('Racer', 12, 2), ('Racer', -1, 2), ('Racer 2', 3, 1)]));
  });

  test('stores cover and details for every file of a game, on one lookup',
      () async {
    final dir = await system(
        'ps1', 12, ['Racer (Disc 1).chd', 'Racer (Disc 2).chd']);
    final d = downloads();
    final result = await d.download(await d.uncovered());

    expect((result.got[ArtKind.covers], result.notFound, result.left), (1, 0, 0));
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
    expect(asked.map((u) => u.path), contains(contains('front')));
    expect(asked.map((u) => u.path), isNot(contains(contains('Images'))));
    expect(await d.uncovered(), isEmpty);
    expect(ScanRun.busy, isFalse);
  });

  test('a game, its update and a second copy take one lookup', () async {
    await system('3ds', 62, [
      'Racer (EUR) decrypted.cci',
      'Racer Update v1.2 (USA) decrypted.cia',
      'Racer (Japan).cci',
    ]);
    final d = downloads();
    final result = await d.download(await d.uncovered());
    expect((result.got[ArtKind.covers], searches()), (1, 1));
    expect(await d.uncovered(), isEmpty);
  });

  test('an update goes to the game it fits, and to no other', () async {
    await system('3ds', 62, [
      'Racer 3D (EUR).cci',
      'Racer Update v1.2 (EUR).cia',
      'Racers (USA).cci',
      'Rally 1 (USA).cci',
      'Rally 2 (USA).cci',
      'Rally Update v1.1 (USA).cia',
    ]);
    expect([for (final g in await downloads().uncovered()) (g.title, g.romPaths.length)],
        [('Racer 3D', 2), ('Racers', 1), ('Rally 1', 1), ('Rally 2', 1), ('Rally', 1)]);
  });

  test('an update shows what its game has, without a lookup', () async {
    final dir = await system('3ds', 62,
        ['Racer (EUR).cci', 'Racer Update v1.2 (EUR).cia']);
    final game = p.join(dir, 'Racer (EUR).cci');
    final update = p.join(dir, 'Racer Update v1.2 (EUR).cia');
    await store.putAll({
      'es-de': [
        ScrapedGame(romPath: game, title: 'Racer', desc: 'Cars.', images: {'boxart': 'x.png'})
      ]
    });
    final d = downloads();
    expect(await d.uncovered(), isEmpty);
    expect((store.get(update)!.thumbPath, store.get(update)!.desc), ('x.png', 'Cars.'));
    expect(asked, isEmpty);

    // A cover picked for the game alone can be taken back.
    await d.setCover([game], [1], '.png');
    await d.missing();
    expect(store.get(update)!.chosenCover, isNull);
    await d.resetCover([game]);
    expect(store.get(game)!.thumbPath, 'x.png');
  });

  test('files listed as one game share what any of them has', () async {
    addTearDown(clearN3dsFiles);
    final dir = await system('3ds', 62, ['New Racer.cci', 'Racer.cia']);
    final game = p.join(dir, 'New Racer.cci'), other = p.join(dir, 'Racer.cia');
    for (final path in [game, other]) {
      seedN3dsFile(path, const N3dsFile(titleId: '0004000000000100'));
    }
    await store.putAll({
      'es-de': [
        ScrapedGame(romPath: other, title: 'Racer', images: {'boxart': 'x.png'})
      ]
    });
    expect(await downloads().uncovered(), isEmpty);
    expect(store.get(game)!.thumbPath, 'x.png');
  });

  test('a file RetroAchievements knows is looked up by its titles too',
      () async {
    final dir = p.join(tmp.path, 'gbc');
    GameEntry known(String file, int id, String title) =>
        GameEntry.unscanned(p.join(dir, file)).copyWith(
            matched: true, gameId: id, md5: 'aa$id', gameInfo: GameInfo(
                gameId: id,
                title: title,
                consoleName: 'Game Boy Color',
                achievementCount: 1));
    await library.save(SystemData(
      systemId: '',
      systemPath: dir,
      dismissedDuplicatePairs: <String>{},
      consoleId: 6,
      games: [
        known('Racer (U).gbc', 1, 'Racer'),
        // Named after its original, and another game.
        known('Racer (U) [Hack] [Night].gbc', 2, '~Hack~ Racer Night'),
        known('Speedy v2.gbc', 3, 'Racer 2'),
      ],
    ));
    final missing = await downloads().missing();
    expect([for (final g in missing) (g.romPaths.length, g.names.join(' / '), g.md5)], [
      (1, 'Racer', 'aa1'),
      (1, 'Racer Night', 'aa2'),
      (1, 'Speedy v2 / Racer 2', 'aa3'),
    ]);
  });

  test('a search by hand drops words until something comes', () async {
    final d = downloads();
    final r = await d.findCovers('Racer 2 - Night Redux', 3);
    expect([for (final c in r.covers) c.title], ['Racer 2']);
    expect(searches(), 3);
  });

  test('asks in the form the site can find', () async {
    await system('wii', 19, ['Racer, The - Night Run (USA).rvz']);
    await system('switch', -1, ['Racer™ 4꞉ Dawn [0100000000010000][v0].nsp']);
    site = {'The Racer: Night Run': (3, true), 'Racer 4: Dawn': (4, true)};
    final d = downloads();
    expect((await d.download(await d.uncovered())).got[ArtKind.covers], 2);
  });

  test('a game with only downloaded details survives a restart with the rest',
      () async {
    final dir = await system('snes', 3, ['Racer.sfc', 'Other.sfc']);
    final d = downloads();
    await d.download([(await d.uncovered()).firstWhere((g) => g.title == 'Racer')]);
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
    await d.download(await d.uncovered());
    final rom = p.join(dir, 'Racer.sfc');
    await store.putAll({
      'es-de': [ScrapedGame(romPath: rom, title: 'Mine', images: {'boxart': 'mine.png'})]
    });
    expect(store.get(rom)!.title, 'Mine');
    expect(store.get(rom)!.thumbPath, 'mine.png');
    expect(store.get(rom)!.desc, 'Cars.');
  });

  test('a cover picked by hand beats all others, until it is taken back',
      () async {
    final dir = await system(
        'ps1', 12, ['Racer (Disc 1).chd', 'Racer (Disc 2).chd', 'Lone.chd']);
    final discs = [
      for (final n in [1, 2]) p.join(dir, 'Racer (Disc $n).chd')
    ];
    final d = downloads();
    await d.download(await d.uncovered());
    final original = store.get(discs.first)!.thumbPath;

    await d.setCover(discs, [1], '.png');
    final first = store.get(discs.first)!.chosenCover!;
    await d.setCover(discs, [2], '.jpg');
    final second = store.get(discs.last)!.thumbPath!;
    // Pictures are cached by path, so a new one needs a new name.
    expect(second, isNot(first));
    expect(File(second).readAsBytesSync(), [2]);
    expect(File(first).existsSync(), isFalse);
    expect(store.get(discs.first)!.desc, 'Cars.');

    // Another disc set on its own leaves the shared picture alone.
    await d.setCover([discs.first], [3], '.png');
    expect(File(second).existsSync(), isTrue);

    final again = ScrapedStore(baseDir: tmp);
    await again.load();
    expect(again.get(discs.last)!.thumbPath, second);

    expect(d.hasChosen(discs.first), isTrue);
    await d.resetCover(discs);
    expect(d.hasChosen(discs.first), isFalse);
    expect(store.get(discs.first)!.thumbPath, original);
    expect(File(second).existsSync(), isFalse);

    // A game nothing else is known about is forgotten altogether.
    final lone = p.join(dir, 'Lone.chd');
    await d.setCover([lone], [4], '.png');
    expect(await d.uncovered(), isEmpty);
    await d.resetCover([lone]);
    expect(store.get(lone), isNull);
    expect((await d.uncovered()).single.title, 'Lone');
  });

  test('an icon is kept apart from the cover, and added pictures can go',
      () async {
    final dir = await system('ps1', 12, ['Racer (Disc 1).chd', 'Racer (Disc 2).chd']);
    final discs = [
      for (final n in [1, 2]) p.join(dir, 'Racer (Disc $n).chd')
    ];
    String? icon(String rom) => store.get(rom)?.images['icon'];
    final d = downloads();
    await d.setCover(discs, [1], '.png');
    await d.setIcon(discs, (file: null, raPath: '/Images/1.png'));
    await d.resetCover(discs);
    expect(icon(discs.last), 'ra:/Images/1.png');
    // An icon is no cover: the game still wants one.
    expect(await d.uncovered(), isNotEmpty);

    await d.addPicture(discs, [7], '.png');
    await d.addPicture(discs, [8], '.png');
    final second = icon(discs.first)!;
    expect(File(second).readAsBytesSync(), [8]);
    final again = ScrapedStore(baseDir: tmp);
    await again.load();
    expect(again.get(discs.last)!.otherImages, hasLength(2));
    expect(again.get(discs.last)!.images['icon'], second);

    await d.removePicture(discs, second);
    expect(File(second).existsSync(), isFalse);
    expect(icon(discs.first), isNull);
    expect(store.get(discs.first)!.otherImages, hasLength(1));

    final first = store.get(discs.first)!.images.values.single;
    await d.setIcon(discs, (file: first, raPath: null));
    await d.resetIcon(discs);
    expect(icon(discs.first), isNull);
    expect(File(first).existsSync(), isTrue);
  });

  test('near matches and games with no cover are remembered as tried',
      () async {
    // "Rac" finds both racers, and is neither.
    await system('snes', 3, ['Rac.sfc', 'Bare.sfc']);
    final d = downloads();
    final result = await d.download(await d.uncovered());
    expect(result.got, {ArtKind.details: 1});
    expect(result.notFound, 1);

    final later = await downloads().uncovered();
    expect(later.map(d.tried), [true, true]);
    await d.markOffered(later);
    expect((await downloads().uncovered()).map((g) => g.offered), [true, true]);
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
    final result = await d.download(await d.uncovered());
    expect((result.got[ArtKind.covers], result.left, result.stops[TheGamesDb.siteId]),
        (1, 2, LookupStop.limitReached));
    expect(d.theGamesDb.lookupsLeft, 0);
    expect((await d.uncovered()).where(d.tried), isEmpty);
  });

  test('a game waits when its genre could not be looked up', () async {
    await system('snes', 3, ['Racer.sfc']);
    override = (url) =>
        url.path == '/v1/Genres' ? http.Response('down', 503) : null;
    final d = downloads();
    final games = await d.uncovered();
    await d.download(games);
    override = null;
    await d.download(games);
    expect(store.get(p.join(tmp.path, 'snes', 'Racer.sfc'))?.genre, 'Racing');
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
    expect((await d.download(await d.uncovered())).stops[TheGamesDb.siteId], LookupStop.keyRefused);

    asked.clear();
    final none = downloads(key: '');
    expect((await none.download(await none.uncovered())).stops[TheGamesDb.siteId],
        LookupStop.keyRefused);
    expect(asked, isEmpty);
  });

  test('a lost connection stops the run and never logs the key', () async {
    await system('snes', 3, ['Racer.sfc', 'Racer 2.sfc']);
    override = (url) => throw http.ClientException('refused', url);
    LogService.clear();
    final d = downloads();
    final result = await d.download(await d.uncovered());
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
    final result = await d.download(await d.uncovered());
    expect((result.got[ArtKind.covers], result.left), (1, 1));
    expect(result.stops, isEmpty);
  });
}
