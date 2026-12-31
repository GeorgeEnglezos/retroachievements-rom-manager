import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../models/scraped_game.dart';
import '../http_throttle.dart';
import '../log_service.dart';
import '../ra_service.dart' show raHeaders;

/// RARM's TheGamesDB key, given to a build with `--dart-define=TGDB_KEY=...`
/// (see docs/RELEASING.md). Empty in a build made without it. The site counts
/// lookups per key and internet connection, so users don't share a limit.
const theGamesDbKey = String.fromEnvironment('TGDB_KEY');

/// Why TheGamesDB can't answer any more lookups for now.
enum LookupStop { limitReached, keyRefused, unreachable }

class LookupStopped implements Exception {
  final LookupStop reason;
  const LookupStopped(this.reason);
}

/// A game found online: its details, and where its cover is.
typedef OnlineGame = ({int id, ScrapedGame details, Uri? cover});

/// Looks games up on thegamesdb.net. Every request but [checkLimit] and
/// [cover] costs one of the month's lookups.
///
/// The key travels in the address, so never log an address or a caught
/// network error from here: both spell it out.
class TheGamesDb {
  /// Saved with every downloaded game, like a frontend's id. Never change it.
  static const id = 'thegamesdb';

  final String key;
  final HttpThrottle _http;

  TheGamesDb({http.Client? client, this.key = theGamesDbKey, Duration? minGap})
      : _http = HttpThrottle(
          client: client,
          headers: raHeaders,
          minGap: minGap ?? const Duration(milliseconds: 350),
        );

  /// Lookups left this month, and when they are all back. Null until known.
  int? lookupsLeft;
  Duration? renewsIn;

  /// RARM console id -> TheGamesDB platforms. Arcade is left out: its files
  /// have short codes for names, which would only use up lookups.
  static const platforms = <int, List<int>>{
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

  /// Asks how many lookups are left. Free. Leaves [lookupsLeft] alone when the
  /// site can't be reached.
  Future<void> checkLimit() async {
    try {
      await _get('/v1/API/Limit', const {});
    } on LookupStopped {
      // Shown when a download runs into it.
    }
  }

  /// The game called exactly [title] on [consoleId], or null. A near match is
  /// no match: a wrong cover is worse than none.
  Future<OnlineGame?> find(String title, int consoleId) async {
    final wanted = titleKey(title);
    final on = platforms[consoleId];
    if (wanted.isEmpty || on == null) return null;
    final json = await _get('/v1.1/Games/ByGameName', {
      'name': title,
      'filter[platform]': on.join(','),
      'fields': 'overview,players,publishers,genres,alternates',
      'include': 'boxart',
    });
    // An empty result comes as [] where a filled one is {...}.
    final games = _list(_map(json['data'])['games'])
        .map(_map)
        .where((g) => [g['game_title'], ..._list(g['alternates'])]
            .any((t) => t is String && titleKey(t) == wanted))
        .where((g) => g['id'] is int)
        .toList();
    if (games.isEmpty) return null;
    final art = _map(_map(json['include'])['boxart']);
    final base = _map(art['base_url'])['medium'];
    String? front(Map<String, dynamic> game) =>
        _list(_map(art['data'])['${game['id']}'])
            .map(_map)
            .where((a) => a['side'] == 'front')
            .map((a) => a['filename'])
            .whereType<String>()
            .firstOrNull;
    final game =
        games.firstWhere((g) => front(g) != null, orElse: () => games.first);
    final file = front(game);
    return (
      id: game['id'] as int,
      cover: file == null || base is! String ? null : Uri.tryParse('$base$file'),
      details: ScrapedGame(
        romPath: '',
        title: _text(game['game_title']) ?? title,
        desc: _text(game['overview']),
        releaseDate: _text(game['release_date']),
        players: _text(game['players']),
        developer: await _named('Developers', game['developers']),
        publisher: await _named('Publishers', game['publishers']),
        genre: await _named('Genres', game['genres']),
      ),
    );
  }

  /// The picture at [url], or null when it isn't there. Free.
  Future<List<int>?> cover(Uri url) async {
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
    final wanted = _list(ids);
    if (wanted.isEmpty) return null;
    var names = _names[list];
    if (names == null) {
      _names[list] = names = const {};
      try {
        final json = await _get('/v1/$list', const {});
        _names[list] = names = _map(_map(json['data'])[list.toLowerCase()]);
      } on LookupStopped {
        // The game keeps its other details; the next lookup reports the stop.
      }
    }
    final found = [for (final id in wanted) ?_text(_map(names?['$id'])['name'])];
    return found.isEmpty ? null : found.join(', ');
  }

  Future<Map<String, dynamic>> _get(
      String path, Map<String, String> query) async {
    if (key.isEmpty) throw const LookupStopped(LookupStop.keyRefused);
    final res = await _fetch(
        Uri.https('api.thegamesdb.net', path, {'apikey': key, ...query}));
    Map<String, dynamic> json;
    try {
      json = _map(jsonDecode(utf8.decode(res.bodyBytes)));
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

Map<String, dynamic> _map(Object? json) =>
    json is Map<String, dynamic> ? json : const {};
List<dynamic> _list(Object? json) => json is List ? json : const [];
String? _text(Object? json) {
  final text = json == null ? '' : '$json'.trim();
  return text.isEmpty ? null : text;
}

const _plain = {
  'à': 'a', 'á': 'a', 'â': 'a', 'ã': 'a', 'ä': 'a', 'å': 'a', 'ç': 'c',
  'è': 'e', 'é': 'e', 'ê': 'e', 'ë': 'e', 'ì': 'i', 'í': 'i', 'î': 'i',
  'ï': 'i', 'ñ': 'n', 'ò': 'o', 'ó': 'o', 'ô': 'o', 'õ': 'o', 'ö': 'o',
  'ō': 'o', 'ù': 'u', 'ú': 'u', 'û': 'u', 'ü': 'u', 'ū': 'u', '&': ' and ',
};
final _leadingArticle = RegExp(r'^(the|an|a)\s+');
final _movedArticle = RegExp(r',\s*(the|an|a)(?=\s*$|\s*[-:])');
final _notALetter = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

/// [title] as compared: "Racer, The - Night Run" and "The Racer: Night Run"
/// are the same game, "Racer" and "Racer 2" are not.
String titleKey(String title) => title
    .toLowerCase()
    .split('')
    .map((c) => _plain[c] ?? c)
    .join()
    .trim()
    .replaceFirst(_leadingArticle, '')
    .replaceFirst(_movedArticle, '')
    .replaceAll(_notALetter, '');
