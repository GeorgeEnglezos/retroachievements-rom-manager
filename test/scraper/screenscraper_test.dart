import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/models/game_entry.dart';
import 'package:rarm/models/system_data.dart';
import 'package:rarm/services/library.dart';
import 'package:rarm/services/log_service.dart';
import 'package:rarm/services/pref_keys.dart';
import 'package:rarm/services/scraper/artwork_download.dart';
import 'package:rarm/services/scraper/artwork_site.dart';
import 'package:rarm/services/scraper/scraped_store.dart';
import 'package:rarm/services/scraper/screenscraper.dart';
import 'package:rarm/services/scraper/thegamesdb.dart';
import 'package:rarm/services/secret_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

const ss = ScreenScraper.siteId, tgdb = TheGamesDb.siteId;

void main() {
  late Directory tmp;
  late Library library;
  late ScrapedStore store;
  late List<Uri> asked;
  late int used, misses;

  /// ROM name -> the game the site answers with, as it guesses.
  late Map<String, Map<String, Object?>> games;

  /// What TheGamesDB has a cover for.
  late Set<String> other;
  http.Response? Function(Uri)? override;

  Map<String, Object?> game(int id, String name,
          {List<String> boxes = const ['jp', 'us'], String notgame = 'false'}) =>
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
          for (final b in boxes)
            {'type': 'box-2D', 'region': b, 'url': 'https://evil.example/$b'},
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
    final d = found.details;
    expect((d.title, d.desc, d.genre, d.releaseDate, d.players, d.rating),
        ('Racer: Dawn', 'Cars.', 'Racing', '1994-05-06', '1-2', '0.8'));
    expect(found.cover!.url.queryParameters['media'], 'box-2D(eu)');
    expect(found.cover!.file, 'screenscraper_1.jpg');
    expect(await s.find('Rac', 3), isNull);
    expect(await s.find('Tool', 3), isNull);
    expect((await s.find('Bare', 3))!.cover, isNull);
    expect(await s.find('Racer', 27), isNull);

    // One RARM console can be two of the site's.
    asked.clear();
    await s.find('Nothing', 53);
    expect([for (final u in asked) u.queryParameters['systemeid']], ['45', '46']);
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
    final r = await d.download(await d.missing());
    expect((r.covers, r.notFound, r.left, r.stops.length), (3, 1, 0, 0));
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
    expect((await d.missing()).single.tried, isTrue);
  });

  test('signing in gives games TheGamesDB lacked a fresh try, only there',
      () async {
    FlutterSecureStorage.setMockInitialValues({});
    await snes(['Racer', 'Nowhere']);
    final before = downloads();
    await before.download(await before.missing());
    expect(askedAt(atSs), isEmpty);
    expect((await before.missing()).map((g) => g.tried), [true, true]);

    asked.clear();
    final d = downloads();
    await d.missing();
    expect(await d.screenScraper.signIn('Player', 'pass&word'), isNull);
    final missing = await d.missing();
    expect(missing.map((g) => g.tried), [false, false]);
    final r = await d.download(missing);
    expect((r.covers, r.notFound), (1, 1));
    expect(askedAt(atTgdb), isEmpty);

    // Asked again by hand, every site is.
    asked.clear();
    await d.download(await d.missing());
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
    expect((await downloads().missing()).single.tried, isTrue);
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
      final r = await d.download(await d.missing());
      expect((r.covers, r.notFound, r.left, r.stops[ss], r.stops[tgdb]),
          (1, 0, 2, stop, null), reason: '$status');
      expect(askedAt(atSs).toSet(), hasLength(1));
      // Not asked there, so not counted as not found there.
      if (stop != LookupStop.signInRefused) {
        expect((await d.missing()).map((g) => g.tried), [false, false]);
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
      await d.download(await d.missing());
    }
    final log = [for (final e in LogService.entries) '$e ${e.message}'].join();
    expect(LogService.entries, isNotEmpty);
    for (final secret in ['pass', 'dev', 'k3y', 'Player']) {
      expect(log, isNot(contains(secret)));
    }
  });
}
