import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

import '../../models/scraped_game.dart';
import '../http_throttle.dart';
import '../log_service.dart';
import '../ra_service.dart' show raHeaders;
import 'artwork_site.dart';

/// RARM's TheGamesDB key, given to a build with `--dart-define=TGDB_KEY=...`
/// (see docs/RELEASING.md). Empty in a build made without it. The site counts
/// lookups per key and internet connection, so users don't share a limit.
const theGamesDbKey = String.fromEnvironment('TGDB_KEY');

/// Looks games up on thegamesdb.net. Every request but [picture] costs one of the
/// month's lookups.
///
/// The key travels in the address, so never log an address or a caught
/// network error from here: both spell it out.
class TheGamesDb extends ArtworkSite {
  static const siteId = 'thegamesdb';
  @override
  String get id => siteId;

  final String key;
  final HttpThrottle _http;

  TheGamesDb({http.Client? client, String key = theGamesDbKey, Duration? minGap})
      // A pasted key easily brings a space along.
      : key = key.trim(),
        _http = HttpThrottle(
          client: client,
          headers: raHeaders,
          minGap: minGap ?? const Duration(milliseconds: 350),
        );

  /// Lookups left this month, and when they are all back. Null until known.
  @override
  int? lookupsLeft;
  Duration? renewsIn;

  @override
  bool get ready => key.isNotEmpty;

  @override
  bool offers(ArtKind kind) =>
      kind != ArtKind.boxes3d && kind != ArtKind.media;

  @override
  Map<int, List<int>> get consoles => _platforms;
  static const _platforms = <int, List<int>>{
    1: [18, 36], 2: [3], 3: [6], 4: [4], 5: [5], 6: [41], 7: [7], 8: [34],
    9: [21], 10: [33], 11: [35], 12: [10], 13: [4924], 14: [4922, 4923],
    15: [20], 16: [2], 17: [28], 18: [8], 19: [9], 21: [11], 23: [4927],
    24: [4957], 25: [22], 28: [4918], 29: [4929], 33: [4949], 37: [4914],
    38: [4942], 39: [17], 40: [16], 41: [13], 43: [25], 44: [31], 45: [32],
    46: [4939], 47: [4933], 49: [4930], 51: [27], 53: [4925, 4926],
    56: [4956, 24], 57: [4928], 62: [4912], 63: [4959], 69: [4948],
    73: [4963], 74: [4994], 76: [4955], 77: [29], 78: [8], 81: [4936],
    -1: [4971], -2: [38], -3: [12], -4: [4919], -5: [39], -6: [14],
    -7: [15], -8: [5021], -9: [4980],
  };

  /// Asks how many lookups are left, which costs one. Leaves [lookupsLeft]
  /// alone when the site can't be reached.
  @override
  Future<void> checkLimit() async {
    try {
      await _get('/v1/API/Limit', const {});
    } on LookupStopped {
      // Shown when a download runs into it.
    }
  }

  @override
  Future<OnlineGame?> find(String title, int consoleId, {String? md5}) async {
    final wanted = titleKey(title);
    if (wanted.isEmpty) return null;
    final (:all, :front) = await _search(title, consoleId);
    final games = all
        .where((g) => [g['game_title'], ...jsonList(g['alternates'])]
            .any((t) => t is String && titleKey(t) == wanted))
        .toList();
    if (games.isEmpty) return null;
    final game =
        games.firstWhere((g) => front(g) != null, orElse: () => games.first);
    Map<ArtKind, OnlinePicture>? others;
    return (
      pictures: (kind) async => [
            ?kind == ArtKind.covers
                ? front(game)
                : (others ??= await _otherPictures(game['id'] as int))[kind],
          ],
      details: () async => ScrapedGame(
            romPath: '',
            title: jsonText(game['game_title']) ?? title,
            desc: jsonText(game['overview']),
            releaseDate: jsonText(game['release_date']),
            players: jsonText(game['players']),
            developer: await _named('Developers', game['developers']),
            publisher: await _named('Publishers', game['publishers']),
            genre: await _named('Genres', game['genres']),
          ),
    );
  }

  /// The first picture of each kind besides the cover, for one more lookup.
  Future<Map<ArtKind, OnlinePicture>> _otherPictures(int id) async {
    const types = {
      'screenshot': ArtKind.screenshots,
      'titlescreen': ArtKind.titleScreens,
      'fanart': ArtKind.fanArt,
      'clearlogo': ArtKind.logos,
    };
    final json = await _get('/v1/Games/Images',
        {'games_id': '$id', 'filter[type]': types.keys.join(',')});
    final data = jsonMap(json['data']);
    final base = jsonMap(data['base_url'])['large'];
    final out = <ArtKind, OnlinePicture>{};
    for (final a in jsonList(jsonMap(data['images'])['$id']).map(jsonMap)) {
      final kind = types[a['type']];
      final file = a['filename'];
      final url = base is String && file is String
          ? Uri.tryParse('$base$file')
          : null;
      if (kind == null || url == null) continue;
      out[kind] ??= (
        url: url,
        file: '${id}_${kind.image}${p.url.extension(url.path)}',
      );
    }
    return out;
  }

  /// The games the site lists for [title], for one lookup, and how to get each
  /// one's front cover.
  Future<
      ({
        List<Map<String, dynamic>> all,
        OnlinePicture? Function(Map<String, dynamic> game) front,
      })> _search(String title, int consoleId) async {
    final on = _platforms[consoleId];
    if (on == null) return (all: const <Map<String, dynamic>>[], front: (_) => null);
    final json = await _get('/v1.1/Games/ByGameName', {
      'name': _query(title),
      'filter[platform]': on.join(','),
      'fields': 'overview,players,publishers,genres,alternates',
      'include': 'boxart',
    });
    final art = jsonMap(jsonMap(json['include'])['boxart']);
    final base = jsonMap(art['base_url'])['medium'];
    return (
      // An empty result comes as [] where a filled one is {...}.
      all: jsonList(jsonMap(json['data'])['games'])
          .map(jsonMap)
          .where((g) => g['id'] is int)
          .toList(),
      front: (game) {
        final file = jsonList(jsonMap(art['data'])['${game['id']}'])
            .map(jsonMap)
            .where((a) => a['side'] == 'front')
            .map((a) => a['filename'])
            .whereType<String>()
            .firstOrNull;
        final url =
            file == null || base is! String ? null : Uri.tryParse('$base$file');
        return url == null
            ? null
            : (url: url, file: '${game['id']}${p.url.extension(url.path)}');
      },
    );
  }

  @override
  Future<List<FoundCover>> covers(String title, int consoleId) async {
    final (:all, :front) = await _search(title, consoleId);
    return [
      for (final g in all)
        if (front(g) case final cover?)
          (
            site: id,
            title: jsonText(g['game_title']) ?? title,
            region: null,
            url: cover.url,
            file: cover.file,
          ),
    ];
  }

  /// Costs no lookup.
  @override
  Future<List<int>?> picture(Uri url) async {
    final res = await _fetch(url);
    final type = res.headers['content-type'] ?? 'image/';
    return res.statusCode == 200 && type.startsWith('image/')
        ? res.bodyBytes
        : null;
  }

  /// List name -> id -> name. The site gives a game's genres and companies as
  /// numbers.
  // ponytail: three lookups per download run; save the lists to disk if short
  // runs start to eat the month's lookups.
  final _names = <String, Map<String, dynamic>>{};

  Future<String?> _named(String list, Object? ids) async {
    final wanted = jsonList(ids);
    if (wanted.isEmpty) return null;
    var names = _names[list];
    if (names == null) {
      _names[list] = names = const {};
      try {
        final json = await _get('/v1/$list', const {});
        _names[list] = names = jsonMap(jsonMap(json['data'])[list.toLowerCase()]);
      } on LookupStopped {
        // The game keeps its other details; the next lookup reports the stop.
      }
    }
    final found = [for (final id in wanted) ?jsonText(jsonMap(names?['$id'])['name'])];
    return found.isEmpty ? null : found.join(', ');
  }

  Future<Map<String, dynamic>> _get(
      String path, Map<String, String> query) async {
    if (key.isEmpty) throw const LookupStopped(LookupStop.keyRefused);
    final res = await _fetch(
        Uri.https('api.thegamesdb.net', path, {'apikey': key, ...query}));
    Map<String, dynamic> json;
    try {
      json = jsonMap(jsonDecode(utf8.decode(res.bodyBytes)));
    } on FormatException {
      json = const {};
    }
    final left = json['remaining_monthly_allowance'];
    final extra = json['extra_allowance'];
    final renews = json['allowance_refresh_timer'];
    if (left is int) {
      lookupsLeft = (left < 0 ? 0 : left) + (extra is int ? extra : 0);
      renewsIn = renews is int && renews > 0 ? Duration(seconds: renews) : null;
    }
    if (res.statusCode == 401 || res.statusCode == 403) {
      final refused = '${json['status']}'.toLowerCase().contains('invalid');
      throw LookupStopped(
          refused ? LookupStop.keyRefused : LookupStop.limitReached);
    }
    if (res.statusCode != 200 || json.isEmpty) {
      LogService.error('TheGamesDb', '$path answered ${res.statusCode}');
      throw const LookupStopped(LookupStop.unreachable);
    }
    return json;
  }

  Future<http.Response> _fetch(Uri url) async {
    try {
      return await _http.get(url);
    } catch (e) {
      LogService.error('TheGamesDb', '${url.path} failed: ${e.runtimeType}');
      throw const LookupStopped(LookupStop.unreachable);
    }
  }
}

/// [title] as asked for. The site finds nothing for "Racer, The", and often
/// nothing for "Racer - Dawn" when it lists "Racer: Dawn"; asked with a colon it
/// finds both. File names can't hold one, so they carry a dash or a look-alike.
String _query(String title) => title
    .replaceFirstMapped(
        RegExp(r'^(.*?),\s*(the|an|a)(?=\s*$|\s*[-:])', caseSensitive: false),
        (m) => '${m[2]} ${m[1]}')
    .replaceAll('꞉', ':')
    .replaceAll(RegExp(r'\s+-\s+'), ': ')
    .replaceAll(RegExp('[™®©]'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();
