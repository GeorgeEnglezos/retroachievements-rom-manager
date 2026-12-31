import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/models/game_entry.dart';
import 'package:rarm/models/scraped_game.dart';
import 'package:rarm/models/system_data.dart';
import 'package:rarm/services/library.dart';
import 'package:rarm/services/log_service.dart';
import 'package:rarm/services/pref_keys.dart';
import 'package:rarm/services/ra_service.dart' show GameInfo;
import 'package:rarm/services/scraper/art_choices.dart';
import 'package:rarm/services/scraper/artwork_download.dart';
import 'package:rarm/services/scraper/artwork_site.dart';
import 'package:rarm/services/scraper/scraped_store.dart';
import 'package:rarm/services/scraper/screenscraper.dart';
import 'package:rarm/services/scraper/thegamesdb.dart';
import 'package:rarm/services/secret_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

const ss = ScreenScraper.siteId, tgdb = TheGamesDb.siteId;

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
  late Directory tmp;
  late Library library;
  late ScrapedStore store;
  late List<Uri> asked;
  late int used, misses;

  /// ROM name -> the game the site answers with, as it guesses.
  late Map<String, Map<String, Object?>> games;

  /// What a search by name lists. The site's "none" is one empty game.
  late List<Map<String, Object?>> found;

  /// What TheGamesDB has a cover for.
  late Set<String> other;
  http.Response? Function(Uri)? override;

  Map<String, Object?> game(int id, String name,
          {List<String> boxes = const ['jp', 'us'],
          Map<String, String?> art = const {},
          String notgame = 'false'}) =>
      {
        'id': '$id',
        'notgame': notgame,
        'noms': [
          {'region': 'jp', 'text': 'レーサー $id'},
          {'region': 'us', 'text': name},
        ],
        'editeur': {'id': '1', 'text': 'Maker'},
        'joueurs': {'text': '1-2'},
        'note': {'text': '16'},
        'synopsis': [
          {'langue': 'fr', 'text': 'Des voitures.'},
          {'langue': 'en', 'text': 'Cars.'},
        ],
        'dates': [
          {'region': 'jp', 'text': '1993-01-01'},
          {'region': 'us', 'text': '1994-05-06'},
        ],
        'genres': [
          for (final (name, main) in [('Racing / Kart', '0'), ('Racing', '1')])
            {
              'principale': main,
              'noms': [
                {'langue': 'fr', 'text': 'Course'},
                {'langue': 'en', 'text': name},
              ]
            }
        ],
        'medias': [
          {'type': 'ss', 'region': 'wor'},
          {'type': 'sstitle', 'region': 'wor'},
          {'type': 'box-3D', 'region': 'us'},
          {'type': 'support-2D', 'region': 'us'},
          for (final b in boxes)
            {'type': 'box-2D', 'region': b, 'url': 'https://evil.example/$b'},
          for (final a in art.entries)
            {'type': a.key, 'region': ?a.value, 'url': 'https://evil.example/a'},
        ],
      };

  http.Response json(Object body) => http.Response(jsonEncode(body), 200,
      headers: {'content-type': 'application/json; charset=utf-8'});
  http.Response text(String body, int status) =>
      http.Response.bytes(utf8.encode(body), status,
          headers: {'content-type': 'text/html; charset=utf-8'});

  Future<http.Response> answer(http.Request r) async {
    asked.add(r.url);
    if (override?.call(r.url) case final other?) return other;
    final q = r.url.queryParameters;
    if (r.url.host == 'cdn.example' || r.url.path.endsWith('mediaJeu.php')) {
      return http.Response.bytes([1, 2, 3], 200,
          headers: {'content-type': 'image/png'});
    }
    if (r.url.path.endsWith('Games/Images')) {
      return json({
        'remaining_monthly_allowance': 50,
        'data': {
          'base_url': {'large': 'https://cdn.example/large/'},
          'images': {
            q['games_id']: [
              for (final t in ['fanart', 'fanart', 'clearlogo', 'titlescreen'])
                {'type': t, 'side': null, 'filename': '$t/7-1.png'},
            ]
          }
        },
      });
    }
    if (r.url.host == 'api.thegamesdb.net') {
      final hit = other.contains(q['name']);
      return json({
        'remaining_monthly_allowance': 50,
        'data': {
          'games': [
            if (hit) {'id': 7, 'game_title': q['name'], 'overview': 'Other.'}
          ]
        },
        'include': {
          'boxart': {
            'base_url': {'medium': 'https://cdn.example/'},
            'data': {
              '7': [
                {'side': 'front', 'filename': '7.jpg'}
              ]
            }
          }
        },
      });
    }
    if (q['sspassword'] != 'pass&word') {
      return text('Erreur de login : Vérifier les identifiants utilisateurs !', 403);
    }
    used++;
    // Every number is a text.
    final user = {
      'maxrequestsperday': '100',
      'requeststoday': '$used',
      'maxrequestskoperday': '10',
      'requestskotoday': '$misses',
    };
    if (r.url.path.endsWith('ssuserInfos.php')) {
      return json({
        'response': {'ssuser': user}
      });
    }
    if (r.url.path.endsWith('jeuRecherche.php')) {
      return json({
        'response': {'ssuser': user, 'jeux': found}
      });
    }
    final hit = games[q['romnom']];
    if (hit == null) {
      misses++;
      return text('Erreur : Rom/Iso/Dossier non trouvée !', 404);
    }
    return json({
      'response': {'ssuser': user, 'jeu': hit}
    });
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({
      PrefKeys.screenScraperUser: 'Player',
      PrefKeys.screenScraperPassword: 'pass&word',
    });
    SecretStore.resetForTest();
    tmp = Directory.systemTemp.createTempSync('screenscraper');
    library = Library(baseDir: tmp);
    store = ScrapedStore(baseDir: tmp);
    asked = [];
    used = misses = 0;
    games = {'Racer': game(1, 'Racer')};
    found = [{}];
    other = {};
    override = null;
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  ScreenScraper site({String devId = 'dev&id'}) => ScreenScraper(
      client: MockClient(answer),
      devId: devId,
      devPassword: 'dev pw',
      minGap: Duration.zero,
      retryAfter: Duration.zero);

  ArtworkDownloads downloads() => ArtworkDownloads(
        baseDir: tmp,
        library: library,
        store: store,
        screenScraper: site(),
        theGamesDb: TheGamesDb(
            client: MockClient(answer), key: 'k3y', minGap: Duration.zero),
      );

  Future<String> snes(List<String> files) async {
    final dir = p.join(tmp.path, 'snes');
    await library.save(SystemData(
      systemId: '',
      systemPath: dir,
      dismissedDuplicatePairs: <String>{},
      consoleId: 3,
      games: [for (final f in files) GameEntry.unscanned(p.join(dir, '$f.sfc'))],
    ));
    return dir;
  }

  List<String> askedAt(String page) => [
        for (final u in asked)
          if (u.path.endsWith(page))
            u.queryParameters['romnom'] ?? u.queryParameters['name'] ?? '',
      ];
  const atSs = 'jeuInfos.php', atTgdb = 'ByGameName';

  group('sign-in', () {
    test('is kept only when the site takes it', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final s = site();
      await s.load();
      expect(s.ready, isFalse);
      expect(await s.signIn('Player', 'wrong'), LookupStop.signInRefused);
      expect((s.username, s.ready, s.signInRefused), (null, false, false));
      expect(await SecretStore.read(PrefKeys.screenScraperPassword), isNull);

      expect(await s.signIn(' Player ', 'pass&word'), isNull);
      expect((s.username, s.lookupsLeft), ('Player', 99));
      final again = site();
      await again.load();
      expect(again.ready, isTrue);

      await again.signOut();
      final out = site();
      await out.load();
      expect(out.username, isNull);
    });

    test('says when it is RARM the site refuses, or the site is closed',
        () async {
      final s = site();
      for (final (status, body, stop) in [
        (403, 'Erreur de login : Vérifier vos identifiants développeur !',
            LookupStop.keyRefused),
        (426, '', LookupStop.keyRefused),
        (430, '', LookupStop.limitReached),
        (423, '', LookupStop.unreachable),
        (401, '', LookupStop.unreachable),
        (200, 'maintenance', LookupStop.unreachable),
      ]) {
        override = (_) => text(body, status);
        expect(await s.signIn('Player', 'pass&word'), stop, reason: '$status');
      }
    });

    test('a build without the login never asks', () async {
      final s = site(devId: '');
      await s.load();
      expect((s.available, s.ready), (false, false));
      expect(await s.signIn('Player', 'pass&word'), LookupStop.keyRefused);
      expect(asked, isEmpty);
    });
  });

  test('finds a game by its exact title, whatever the site guesses', () async {
    games = {
      'Racer - Dawn': game(1, 'Racer : Dawn', boxes: ['jp', 'eu']),
      'Rac': game(2, 'Racer'),
      'Tool': game(3, 'Tool', notgame: 'true'),
      'Bare': game(4, 'Bare', boxes: []),
    };
    final s = site();
    await s.load();
    final found = (await s.find('Racer - Dawn', 3))!;
    final d = await found.details();
    expect((d.title, d.desc, d.genre, d.releaseDate, d.players, d.rating),
        ('Racer: Dawn', 'Cars.', 'Racing', '1994-05-06', '1-2', '0.8'));
    final cover = (await found.pictures(ArtKind.covers)).first;
    expect(cover.url.queryParameters['media'], 'box-2D(eu)');
    expect(cover.file, 'screenscraper_1.jpg');
    expect(await s.find('Rac', 3), isNull);
    expect(await s.find('Tool', 3), isNull);
    expect(await (await s.find('Bare', 3))!.pictures(ArtKind.covers), isEmpty);
    expect(await s.find('Racer', 27), isNull);

    // By the file it has the game under, or by the ROM's contents.
    games = {
      'Racer': {...game(5, "Someone's Racer"), 'rom': {'romfilename': 'Racer (USA).sfc'}},
      'My Hack': {...game(6, 'Racer Night'), 'rom': {'rommd5': 'AB12'}},
    };
    expect(await s.find('Racer', 3), isNotNull);
    expect(await s.find('My Hack', 3), isNull);
    expect(await s.find('My Hack', 3, md5: 'cd34'), isNull);
    expect(await s.find('My Hack', 3, md5: 'ab12'), isNotNull);
    expect(asked.last.queryParameters['md5'], 'ab12');

    // One RARM console can be two of the site's.
    asked.clear();
    await s.find('Nothing', 53);
    expect([for (final u in asked) u.queryParameters['systemeid']], ['45', '46']);
  });

  test('a search by hand lists every box of every likely game', () async {
    games = {'Racer Dawn': game(1, 'Racer : Dawn')};
    found = [
      game(1, 'Racer : Dawn'),
      game(2, 'Racer Dawn', boxes: ['wor']),
      game(3, 'Tool', notgame: 'true'),
      game(4, 'Bare', boxes: []),
    ];
    other = {'Racer Dawn'};
    final d = downloads();
    await d.screenScraper.load();
    final r = await d.findCovers(' Racer Dawn ', 3);
    expect(r.stops, isEmpty);
    expect([for (final c in r.covers) (c.site, c.title, c.region)], [
      (ss, 'Racer: Dawn', 'jp'),
      (ss, 'Racer: Dawn', 'us'),
      (ss, 'Racer Dawn', 'wor'),
      (tgdb, 'Racer Dawn', null),
    ]);
    expect(await d.picture(r.covers.first), [1, 2, 3]);
    expect(asked.map((u) => u.host), isNot(contains('evil.example')));

    // One site down, the other still answers.
    override = (u) => u.host == 'api.screenscraper.fr' ? text('', 430) : null;
    final half = await d.findCovers('Racer Dawn', 3);
    expect(half.stops, {ss: LookupStop.limitReached});
    expect(half.covers.single.site, tgdb);
    expect((await d.findCovers('Racer Dawn', 27)).covers, isEmpty);
  });

  test('a list of games in a shape nobody expects is no covers, not a crash',
      () async {
    final s = site();
    await s.load();
    for (final jeux in [
      null,
      'none',
      <String, Object?>{},
      {'0': game(9, 'Racer')},
      [null, 3, 'x', <String, Object?>{}],
      [
        {'id': 9, 'noms': 'x', 'medias': 5}
      ],
    ]) {
      override = (u) => u.path.endsWith('jeuRecherche.php')
          ? json({
              'response': {'jeux': jeux}
            })
          : null;
      expect(await s.covers('Unknown', 3), isEmpty, reason: '$jeux');
    }
    // Ids come as text or as numbers.
    override = (u) => u.path.endsWith('jeuRecherche.php')
        ? json({
            'response': {
              'jeux': [
                {...game(9, 'Racer'), 'id': 9}
              ]
            }
          })
        : null;
    expect(await s.covers('Unknown', 3), isNotEmpty);
  });

  SitePick from(String site, {bool only = false}) => (site: site, only: only);

  test('looks only where asked, for only what is asked', () async {
    other = {'Racer', 'Rare'};
    final dir = await snes(['Racer', 'Rare']);
    final d = downloads();
    var r = await d.download(
        await d.missing(),
        const ArtChoices(kinds: {ArtKind.details})
            .withPick(ArtKind.details, from(ss, only: true)));
    expect(r.got, {ArtKind.details: 1});
    expect(r.notFound, 1);
    expect(askedAt(atTgdb), isEmpty);
    final racer = p.join(dir, 'Racer.sfc');
    expect((store.get(racer)!.desc, store.get(racer)!.thumbPath), ('Cars.', null));
    // A search for details says nothing about covers.
    final missing = await d.missing();
    expect(missing.map(d.tried), [false, false]);
    expect([for (final g in missing) g.lacks[ArtKind.details]],
        [null, {ss}]);

    r = await d.download(
        missing, _Covers.only.withPick(ArtKind.covers, from(tgdb, only: true)));
    expect(r.got, {ArtKind.covers: 2});
    final rare = store.get(p.join(dir, 'Rare.sfc'))!;
    expect((rare.title, rare.desc), ('', null));
    expect(rare.thumbPath, isNotNull);
  });

  test('each kind comes from its own site, on one lookup there', () async {
    games['Racer'] = game(1, 'Racer', art: {'fanart': null, 'wheel': 'eu'});
    other = {'Racer'};
    final dir = await snes(['Racer']);
    final d = downloads();
    final r = await d.download(
        await d.missing(),
        ArtChoices(kinds: {...ArtKind.values})
            .withPick(ArtKind.details, from(tgdb))
            .withPick(ArtKind.titleScreens, from(tgdb))
            .withPick(ArtKind.logos, from(tgdb)));
    expect(r.got, {for (final k in ArtKind.values) k: 1});
    expect((askedAt(atSs).length, askedAt(atTgdb).length), (1, 1));
    expect(askedAt('Games/Images'), hasLength(1));
    final got = store.get(p.join(dir, 'Racer.sfc'))!;
    // ScreenScraper says "Cars.", and is not the one picked for details.
    expect(got.desc, 'Other.');
    expect({for (final e in got.images.entries) e.key: p.basename(e.value)}, {
      'boxart': 'screenscraper_1.jpg',
      'screenshot': 'screenscraper_1_screenshot.jpg',
      'title': '7_title.png',
      'box3d': 'screenscraper_1_box3d.png',
      'media': 'screenscraper_1_media.png',
      'fanart': 'screenscraper_1_fanart.jpg',
      'marquee': '7_marquee.png',
    });
    expect([
      for (final u in asked)
        if (u.path.endsWith('mediaJeu.php'))
          (u.queryParameters['media'], u.queryParameters['outputformat'])
    ], [
      ('box-2D(us)', 'jpg'),
      ('ss(wor)', 'jpg'),
      ('box-3D(us)', 'png'),
      ('support-2D(us)', 'png'),
      ('fanart', 'jpg'),
    ]);
    expect(asked.map((u) => u.host), isNot(contains('evil.example')));
    expect(await d.missing(), isEmpty);
  });

  test('a picture it lists but does not have gives way to the next', () async {
    games['Racer'] = game(1, 'Racer', art: {'wheel': 'us'});
    (games['Racer']!['medias'] as List).add({'type': 'wheel', 'region': 'wor'});
    final dir = await snes(['Racer']);
    override = (u) => u.queryParameters['media'] == 'wheel(us)'
        ? text('NOMEDIA', 200)
        : null;
    final d = downloads();
    final r = await d.download(
        await d.missing(), const ArtChoices(kinds: {ArtKind.logos}));
    expect(r.got, {ArtKind.logos: 1});
    expect([for (final u in asked) ?u.queryParameters['media']],
        ['wheel(us)', 'wheel(wor)']);
    expect(store.get(p.join(dir, 'Racer.sfc'))!.images, contains('marquee'));
  });

  test('only what the first site lacks costs the other one a lookup',
      () async {
    games['Racer'] = game(1, 'Racer', art: {'wheel-hd': 'us', 'wheel': 'us'});
    other = {'Racer'};
    await snes(['Racer']);
    final all = ArtChoices(kinds: {...ArtKind.values});
    var d = downloads();
    // Not allowed to look elsewhere for fan art.
    var r = await d.download(await d.missing(),
        all.withPick(ArtKind.fanArt, from(ss, only: true)));
    expect(r.got.keys, isNot(contains(ArtKind.fanArt)));
    expect((r.notFound, r.left), (0, 0));
    expect(askedAt(atTgdb), isEmpty);
    expect([for (final u in asked) u.queryParameters['media']],
        contains('wheel-hd(us)'));

    // Allowed, it asks only the site not asked yet, and remembers across runs.
    asked.clear();
    d = downloads();
    final left = (await d.missing()).single;
    expect(left.lacks, {ArtKind.fanArt: {ss}});
    expect(d.isNew(left, ArtKind.fanArt, all), isTrue);
    r = await d.download([left], all);
    expect(r.got, {ArtKind.fanArt: 1});
    expect(askedAt(atSs), isEmpty);
    expect(askedAt(atTgdb), ['Racer']);
  });

  test('a site that stops leaves its kinds waiting, not found missing',
      () async {
    await snes(['Racer']);
    other = {'Racer'};
    override = (u) => u.path.endsWith('Games/Images')
        ? http.Response('{"status":"used up","remaining_monthly_allowance":0}', 403)
        : null;
    final d = downloads();
    final r = await d.download(await d.missing(),
        const ArtChoices(kinds: {ArtKind.covers, ArtKind.fanArt}));
    expect(r.got, {ArtKind.covers: 1});
    expect((r.notFound, r.left), (0, 1));
    expect(r.stops, {tgdb: LookupStop.limitReached});
    expect((await d.missing()).single.lacks[ArtKind.fanArt], {ss});
  });

  test('fan art is no cover, and pictures RetroAchievements has are not missing',
      () async {
    final dir = await snes(['Racer', 'Known', 'Unopened']);
    await store.putAll({
      'es-de': [
        ScrapedGame.untitled(p.join(dir, 'Racer.sfc'),
            images: {
              'fanart': 'f.png', 'wheel': 'w.png', 'title': 't.png',
              'support': 's.png',
            })
      ]
    });
    final data = await library.load(dir);
    GameEntry matched(GameEntry g, {GameInfo? info}) => GameEntry(
        filePath: g.filePath, fileName: g.fileName, fileSize: 1, md5: 'm',
        gameId: 1, matched: true, noMatch: false, lastScanned: g.lastScanned,
        gameInfo: info, progress: null, hashConsoleId: 3);
    await library.save(data.copyWith(games: [
      for (final g in data.games)
        switch (g.fileName) {
          'Known.sfc' => matched(g,
              info: GameInfo(
                  gameId: 1, title: 'Known', consoleName: 'SNES',
                  imageIcon: '/Images/1.png', imageIngame: '/Images/2.png',
                  developer: 'Dev', achievementCount: 1)),
          'Unopened.sfc' => matched(g),
          _ => g,
        },
    ]));
    final d = downloads();
    expect({for (final g in await d.missing()) g.title: g.lacks.keys.toSet()}, {
      'Racer': {
        ArtKind.covers, ArtKind.details, ArtKind.screenshots, ArtKind.boxes3d,
      },
      'Known': {
        ArtKind.titleScreens, ArtKind.boxes3d, ArtKind.media, ArtKind.fanArt,
        ArtKind.logos,
      },
      'Unopened': {
        ArtKind.covers, ArtKind.boxes3d, ArtKind.media, ArtKind.fanArt,
        ArtKind.logos,
      },
    });

    // TheGamesDB has no 3D boxes and no cartridges.
    await d.screenScraper.signOut();
    expect([for (final g in await d.missing()) ...g.lacks.keys],
        isNot(anyOf(contains(ArtKind.boxes3d), contains(ArtKind.media))));
  });

  test('choices survive a restart, and a pick of a site not in use', () async {
    SharedPreferences.setMockInitialValues({});
    final d = downloads();
    await d.screenScraper.load();
    final both = d.sitesFor(3), one = [d.theGamesDb];
    List<String> ids(ArtChoices c, List<ArtworkSite> sites) =>
        [for (final s in c.order(ArtKind.logos, sites)) s.id];
    var c = await ArtChoices.load();
    expect(c.kinds, {ArtKind.covers, ArtKind.details});
    expect(ids(c, both), [ss, tgdb]);
    expect(c.order(ArtKind.media, both).single.id, ss);
    expect(c.order(ArtKind.media, one), isEmpty);
    await c
        .tick(ArtKind.logos, true)
        .tick(ArtKind.covers, false)
        .withPick(ArtKind.logos, from(tgdb))
        .save();
    c = await ArtChoices.load();
    expect(c.kinds, {ArtKind.details, ArtKind.logos});
    expect(ids(c, both), [tgdb, ss]);
    c = c.withPick(ArtKind.logos, from(ss, only: true));
    expect(ids(c, both), [ss]);
    expect(ids(c, one), [tgdb]);

    SharedPreferences.setMockInitialValues({PrefKeys.artworkChoices: '{"kinds":3}'});
    expect((await ArtChoices.load()).kinds, hasLength(2));
  });

  test('a day used up, by lookups or by misses, stops before asking', () async {
    for (final use in [() => used = 99, () => misses = 10]) {
      used = misses = 0;
      use();
      final s = site();
      await s.load();
      await s.checkLimit();
      expect(s.lookupsLeft, 0);
      asked.clear();
      await expectLater(s.find('Racer', 3), throwsA(isA<LookupStopped>()));
      expect(asked, isEmpty);
    }
  });

  test('ScreenScraper first, TheGamesDB for what it has no cover of', () async {
    games['Bare'] = game(4, 'Bare', boxes: []);
    other = {'Racer', 'Bare', 'Rare'};
    final dir = await snes(['Racer', 'Bare', 'Rare', 'Nowhere']);
    final d = downloads();
    final r = await d.download(await d.uncovered());
    expect((r.got[ArtKind.covers], r.notFound, r.left, r.stops.length), (3, 1, 0, 0));
    expect(askedAt(atSs), hasLength(4));
    expect(askedAt(atTgdb), isNot(contains('Racer')));

    String cover(String name) =>
        p.basename(store.get(p.join(dir, '$name.sfc'))!.thumbPath!);
    expect(cover('Racer'), 'screenscraper_1.jpg');
    expect(cover('Bare'), '7.jpg');
    // ScreenScraper's words, the other's picture.
    expect(store.get(p.join(dir, 'Bare.sfc'))!.desc, 'Cars.');
    // Its addresses hold both passwords, and may lead anywhere.
    expect(asked.map((u) => u.host), isNot(contains('evil.example')));
    expect((await d.uncovered()).map(d.tried), [true]);
  });

  test('signing in gives games TheGamesDB lacked a fresh try, only there',
      () async {
    FlutterSecureStorage.setMockInitialValues({});
    await snes(['Racer', 'Nowhere']);
    final before = downloads();
    await before.download(await before.uncovered());
    expect(askedAt(atSs), isEmpty);
    expect((await before.uncovered()).map(before.tried), [true, true]);

    asked.clear();
    final d = downloads();
    await d.uncovered();
    expect(await d.screenScraper.signIn('Player', 'pass&word'), isNull);
    final missing = await d.uncovered();
    expect(missing.map(d.tried), [false, false]);
    final r = await d.download(missing);
    expect((r.got[ArtKind.covers], r.notFound), (1, 1));
    expect(askedAt(atTgdb), isEmpty);

    // Asked again by hand, every site is.
    asked.clear();
    await d.download(await d.uncovered());
    expect([...askedAt(atSs), ...askedAt(atTgdb)], ['Nowhere', 'Nowhere']);
  });

  test('keeps what was tried before there was a second site', () async {
    final dir = await snes(['Racer']);
    File(p.join(tmp.path, ArtworkDownloads.folder, 'games.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode({
        'tried': [p.join(dir, 'Racer.sfc').toLowerCase()],
        'offered': <String>[],
      }));
    FlutterSecureStorage.setMockInitialValues({});
    final d = downloads();
    expect((await d.uncovered()).map(d.tried), [true]);
  });

  test('when ScreenScraper stops, TheGamesDB takes over and the rest wait',
      () async {
    await snes(['Racer', 'Rare', 'Nowhere']);
    other = {'Rare'};
    for (final (status, body, stop) in [
      (430, '', LookupStop.limitReached),
      (431, '', LookupStop.limitReached),
      (403, 'identifiants utilisateurs', LookupStop.signInRefused),
      (429, '', LookupStop.unreachable),
    ]) {
      store.clear();
      for (final f in tmp.listSync(recursive: true).whereType<File>()) {
        if (p.basename(f.path) case 'scraped.json' || 'games.json') {
          f.deleteSync();
        }
      }
      asked.clear();
      override = (u) => u.host.contains('screenscraper') ? text(body, status) : null;
      final d = downloads();
      final r = await d.download(await d.uncovered());
      expect((r.got[ArtKind.covers], r.notFound, r.left, r.stops[ss], r.stops[tgdb]),
          (1, 0, 2, stop, null), reason: '$status');
      expect(askedAt(atSs).toSet(), hasLength(1));
      // Not asked there, so not counted as not found there.
      if (stop != LookupStop.signInRefused) {
        expect((await d.uncovered()).map(d.tried), [false, false]);
      }
    }
  });

  test('never logs a login', () async {
    await snes(['Racer', 'Rare']);
    LogService.clear();
    for (final fail in <http.Response Function(Uri)>[
      (u) => throw http.ClientException('refused', u),
      (u) => text('$u', 403),
      (u) => text('$u', 200),
    ]) {
      override = fail;
      final d = downloads();
      await d.download(await d.uncovered());
    }
    final log = [for (final e in LogService.entries) '$e ${e.message}'].join();
    expect(LogService.entries, isNotEmpty);
    for (final secret in ['pass', 'dev', 'k3y', 'Player']) {
      expect(log, isNot(contains(secret)));
    }
  });
}
