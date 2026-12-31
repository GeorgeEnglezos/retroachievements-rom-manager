import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../models/scraped_game.dart';
import '../http_throttle.dart';
import '../log_service.dart';
import '../pref_keys.dart';
import '../ra_service.dart' show raHeaders;
import '../rom_name.dart';
import '../secret_store.dart';
import 'artwork_site.dart';

/// RARM's own ScreenScraper login, given to a build with `--dart-define` (see
/// docs/RELEASING.md). Empty in a build made without it. The site also wants
/// the user's login, and counts the lookups on that.
const _devId = String.fromEnvironment('SS_DEV_ID');
const _devPassword = String.fromEnvironment('SS_DEV_PASSWORD');

/// Looks games up on screenscraper.fr with the user's own free account. One
/// request at a time, which is what a free account may do.
///
/// Both logins travel in the address, and the site repeats them in its
/// answers. So never log an address, an answer or a caught network error, and
/// never keep an address the site sends.
///
/// Notifies when the user signs in or out, or the site refuses the sign-in.
class ScreenScraper extends ArtworkSite with ChangeNotifier {
  static const siteId = 'screenscraper';
  @override
  String get id => siteId;

  final String _id, _password;
  final HttpThrottle _http;

  ScreenScraper({
    http.Client? client,
    String devId = _devId,
    String devPassword = _devPassword,
    Duration? minGap,
    Duration? retryAfter,
  })  : _id = devId.trim(),
        _password = devPassword.trim(),
        _http = HttpThrottle(
          client: client,
          headers: raHeaders,
          minGap: minGap ?? const Duration(milliseconds: 350),
          retryBackoffBase: retryAfter ?? const Duration(seconds: 1),
        );

  /// Whether this build can use the site, once the user signs in.
  bool get available => _id.isNotEmpty && _password.isNotEmpty;

  (String, String)? _user;
  bool _loaded = false;

  /// The signed-in user's name, or null.
  String? get username => _user?.$1;

  /// The site no longer takes the saved sign-in.
  bool signInRefused = false;

  @override
  bool get ready => available && _user != null && !signInRefused;

  /// Lookups left today.
  @override
  int? lookupsLeft;

  /// Reads the saved sign-in, once.
  Future<void> load() async {
    if (_loaded || !available) return;
    _loaded = true;
    final name = await SecretStore.read(PrefKeys.screenScraperUser) ?? '';
    final password =
        await SecretStore.read(PrefKeys.screenScraperPassword) ?? '';
    if (name.isNotEmpty && password.isNotEmpty) {
      _user = (name, password);
      notifyListeners();
    }
  }

  /// Checks a sign-in with the site and keeps it when it is right. Null when
  /// it worked, else why not.
  Future<LookupStop?> signIn(String name, String password) async {
    final (user, left, refused) = (_user, lookupsLeft, signInRefused);
    _user = (name.trim(), password);
    lookupsLeft = null;
    signInRefused = false;
    try {
      await _get('ssuserInfos', const {});
    } on LookupStopped catch (e) {
      _user = user;
      lookupsLeft = left;
      signInRefused = refused;
      return e.reason;
    }
    _loaded = true;
    await SecretStore.write(PrefKeys.screenScraperUser, name.trim());
    await SecretStore.write(PrefKeys.screenScraperPassword, password);
    notifyListeners();
    return null;
  }

  Future<void> signOut() async {
    _user = null;
    lookupsLeft = null;
    signInRefused = false;
    await SecretStore.delete(PrefKeys.screenScraperUser);
    await SecretStore.delete(PrefKeys.screenScraperPassword);
    notifyListeners();
  }

  @override
  Map<int, List<int>> get consoles => _systems;
  static const _systems = <int, List<int>>{
    1: [1], 2: [14], 3: [4], 4: [9], 5: [12], 6: [10], 7: [3], 8: [31],
    9: [20], 10: [19], 11: [2], 12: [57], 13: [28], 14: [25, 82], 15: [21],
    16: [13], 17: [27], 18: [15], 19: [16], 21: [58], 23: [104], 24: [211],
    25: [26], 28: [11], 29: [113, 116], 33: [109], 37: [65], 38: [86, 217],
    39: [22], 40: [23], 41: [61], 43: [29], 44: [48], 45: [115], 46: [102],
    47: [221], 49: [72], 51: [41], 53: [45, 46], 56: [70], 57: [80],
    62: [17], 63: [207], 69: [90], 71: [263], 72: [262], 73: [94], 74: [281],
    76: [114], 77: [171], 78: [15], 80: [216], 81: [106],
    -1: [225], -2: [18], -3: [59], -4: [60], -5: [62], -6: [32], -7: [33],
    -8: [296], -9: [284],
  };

  @override
  Future<void> checkLimit() async {
    try {
      await _get('ssuserInfos', const {});
    } on LookupStopped {
      // Shown when a download runs into it, and [signInRefused] at once.
    }
  }

  @override
  Future<OnlineGame?> find(String title, int consoleId, {String? md5}) async {
    final wanted = titleKey(title);
    if (wanted.isEmpty) return null;
    for (final system in _systems[consoleId] ?? const <int>[]) {
      // The site's search by name misses most titles with a dash or a colon.
      // Asked for a file of that name it finds them, but guesses too:
      // "Racer" also gets "Racer The Beginning", so the title is checked.
      final json = await _get('jeuInfos', {
        'systemeid': '$system',
        'romtype': 'rom',
        'romnom': title,
        'md5': ?md5,
      });
      final game = jsonMap(jsonMap(json?['response'])['jeu']);
      final names = _texts(game['noms'], 'region');
      // The file it knows the game by: "Racer.sfc" for "Someone's Racer", and a
      // hack by its contents, whatever it is called here.
      final rom = jsonMap(game['rom']);
      final file = jsonText(rom['romfilename']);
      if (game['notgame'] == 'true' ||
          !(names.any((n) => titleKey(n.$2) == wanted) ||
              file != null && titleKey(lookupTitle(file)) == wanted ||
              md5 != null &&
                  jsonText(rom['rommd5'])?.toLowerCase() == md5.toLowerCase())) {
        continue;
      }
      return _game(game, names, title, system);
    }
    return null;
  }

  OnlineGame _game(Map<String, dynamic> game, List<(String, String)> names,
      String title, int system) {
    final id = jsonText(game['id']);
    final medias = jsonList(game['medias']).map(jsonMap).toList();
    List<OnlinePicture> pictures(ArtKind kind) {
      if (id == null) return const [];
      // These are see-through around their edges.
      const cutOut = {ArtKind.logos, ArtKind.boxes3d, ArtKind.media};
      final format = cutOut.contains(kind) ? 'png' : 'jpg';
      return [
        for (final type in _types[kind] ?? const <String>[])
          // The site lists some regions it has nothing for, so there are
          // spares; not all of them, as each one is another request.
          for (final region in _ranked([
            for (final m in medias)
              if (m['type'] == type) (jsonText(m['region']) ?? '', ''),
          ]).map((e) => e.$1).toSet().take(3))
            (
              url: _media(id, system, type, region,
                  maxHeight: kind == ArtKind.fanArt ? 1080 : 800,
                  format: format),
              file: kind == ArtKind.covers
                  ? 'screenscraper_$id.jpg'
                  : 'screenscraper_${id}_${kind.image}.$format',
            ),
      ];
    }

    final note = double.tryParse('${jsonMap(game['note'])['text']}');
    final genres = jsonList(game['genres']).map(jsonMap).toList();
    // "Fighting / Versus" is a branch of the main genre "Fighting".
    final main = genres.where((g) => g['principale'] == '1').toList();
    return (
      pictures: (kind) async => pictures(kind),
      details: () async => ScrapedGame(
        romPath: '',
        title: (_best(names)?.$2 ?? title).replaceAll(' : ', ': '),
        desc: _english(game['synopsis']),
        developer: jsonText(jsonMap(game['developpeur'])['text']),
        publisher: jsonText(jsonMap(game['editeur'])['text']),
        genre: jsonText([
          for (final g in main.isEmpty ? genres : main) ?_english(g['noms']),
        ].join(', ')),
        releaseDate: _best(_texts(game['dates'], 'region'))?.$2,
        players: jsonText(jsonMap(game['joueurs'])['text']),
        rating: note == null ? null : '${note / 20}',
      ),
    );
  }

  /// The site's names for each kind of picture, the best first.
  static const _types = {
    ArtKind.covers: ['box-2D'],
    ArtKind.screenshots: ['ss'],
    ArtKind.titleScreens: ['sstitle'],
    ArtKind.boxes3d: ['box-3D'],
    ArtKind.media: ['support-2D'],
    ArtKind.fanArt: ['fanart'],
    ArtKind.logos: ['wheel-hd', 'wheel'],
  };

  static Uri _media(String id, int system, String type, String region,
          {int maxHeight = 800, String format = 'jpg'}) =>
      _address('mediaJeu', {
        'systemeid': '$system',
        'jeuid': id,
        'media': region.isEmpty ? type : '$type($region)',
        'maxheight': '$maxHeight',
        'outputformat': format,
      });

  // Two lookups per system: the search by name misses titles with a dash or a
  // colon, and the one by file name gives a single guess.
  @override
  Future<List<FoundCover>> covers(String title, int consoleId) async {
    final out = <FoundCover>[];
    final seen = <String>{};
    for (final system in _systems[consoleId] ?? const <int>[]) {
      final guess = await _get('jeuInfos',
          {'systemeid': '$system', 'romtype': 'rom', 'romnom': title});
      final search = await _get(
          'jeuRecherche', {'systemeid': '$system', 'recherche': title});
      for (final game in [
        jsonMap(jsonMap(guess?['response'])['jeu']),
        ...jsonList(jsonMap(search?['response'])['jeux']).map(jsonMap),
      ]) {
        final id = jsonText(game['id']);
        if (id == null || game['notgame'] == 'true' || !seen.add(id)) continue;
        final regions = {
          for (final m in jsonList(game['medias']).map(jsonMap))
            if (m['type'] == 'box-2D') jsonText(m['region']) ?? '',
        };
        final name = _best(_texts(game['noms'], 'region'))?.$2 ?? title;
        out.addAll([
          for (final region in regions)
            (
              site: siteId,
              title: name.replaceAll(' : ', ': '),
              region: region.isEmpty ? null : region,
              url: _media(id, system, 'box-2D', region),
              file: 'screenscraper_$id.jpg',
            ),
        ]);
      }
    }
    return out;
  }

  /// The site's lists of one text per region or language.
  static List<(String, String)> _texts(Object? list, String by) => [
        for (final e in jsonList(list).map(jsonMap))
          if (jsonText(e['text']) case final text?) ('${e[by]}', text),
      ];

  static String? _english(Object? list) => _texts(list, 'langue')
      .where((e) => e.$1 == 'en')
      .map((e) => e.$2)
      .firstOrNull;

  /// The one for the region an English title most likely has.
  static (String, String)? _best(List<(String, String)> byRegion) =>
      _ranked(byRegion).firstOrNull;

  /// The regions an English title most likely has first.
  static List<(String, String)> _ranked(List<(String, String)> byRegion) {
    const order = ['us', 'wor', 'eu', 'uk', 'ss'];
    return [
      for (final region in order) ...byRegion.where((e) => e.$1 == region),
      ...byRegion.where((e) => !order.contains(e.$1)),
    ];
  }

  @override
  Future<List<int>?> picture(Uri url) async {
    final res = await _fetch(url.pathSegments.last, url.queryParameters);
    // It answers in text when it has no such picture.
    final type = res?.headers['content-type'] ?? '';
    return type.startsWith('image/') ? res!.bodyBytes : null;
  }

  /// Without the logins, which [_fetch] adds.
  static Uri _address(String page, Map<String, String> query) =>
      Uri.https('api.screenscraper.fr', '/api2/$page.php', query);

  /// The answer of [page], or null when it doesn't know the game.
  Future<Map<String, dynamic>?> _get(
      String page, Map<String, String> query) async {
    final res =
        await _fetch('$page.php', {'output': 'json', ...query});
    if (res == null) {
      if (lookupsLeft case final left? when left > 0) lookupsLeft = left - 1;
      return null;
    }
    Map<String, dynamic> json;
    try {
      json = jsonMap(jsonDecode(utf8.decode(res.bodyBytes)));
    } on FormatException {
      json = const {};
    }
    if (json.isEmpty) {
      LogService.error('ScreenScraper', '$page gave no readable answer');
      throw const LookupStopped(LookupStop.unreachable);
    }
    _readLimit(jsonMap(jsonMap(json['response'])['ssuser']));
    return json;
  }

  /// A day has a limit on lookups, and a lower one on those finding nothing.
  void _readLimit(Map<String, dynamic> user) {
    int? number(String key) => int.tryParse('${user[key]}');
    int? left(String max, String used) => switch ((number(max), number(used))) {
          (final max?, final used?) => max > used ? max - used : 0,
          _ => null,
        };
    final all = left('maxrequestsperday', 'requeststoday');
    final misses = left('maxrequestskoperday', 'requestskotoday');
    if (all != null) lookupsLeft = misses == 0 ? 0 : all;
  }

  /// Null when the site has nothing there.
  Future<http.Response?> _fetch(String page, Map<String, String> query) async {
    final user = _user;
    if (!available) throw const LookupStopped(LookupStop.keyRefused);
    if (user == null) throw const LookupStopped(LookupStop.signInRefused);
    if (lookupsLeft == 0 && page != 'ssuserInfos.php') {
      throw const LookupStopped(LookupStop.limitReached);
    }
    final http.Response res;
    try {
      res = await _http.get(Uri.https('api.screenscraper.fr', '/api2/$page', {
        'devid': _id,
        'devpassword': _password,
        'softname': 'RARM',
        'ssid': user.$1,
        'sspassword': user.$2,
        ...query,
      }));
    } catch (e) {
      LogService.error('ScreenScraper', '$page failed: ${e.runtimeType}');
      throw const LookupStopped(LookupStop.unreachable);
    }
    // 400 is a name it can't read. Errors come as plain text.
    if (res.statusCode == 200) return res;
    if (res.statusCode == 404 || res.statusCode == 400) return null;
    LogService.error('ScreenScraper', '$page answered ${res.statusCode}');
    final stop = switch (res.statusCode) {
      430 || 431 => LookupStop.limitReached,
      426 => LookupStop.keyRefused,
      // It names whose login is wrong: "développeur" or "utilisateurs".
      403 => utf8
              .decode(res.bodyBytes, allowMalformed: true)
              .toLowerCase()
              .contains('utilisateur')
          ? LookupStop.signInRefused
          : LookupStop.keyRefused,
      _ => LookupStop.unreachable,
    };
    if (stop == LookupStop.limitReached) lookupsLeft = 0;
    if (stop == LookupStop.signInRefused) {
      signInRefused = true;
      notifyListeners();
    }
    throw LookupStopped(stop);
  }
}
