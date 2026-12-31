import '../../models/scraped_game.dart';

/// Why a site can't answer any more lookups for now.
enum LookupStop { limitReached, keyRefused, signInRefused, unreachable }

class LookupStopped implements Exception {
  final LookupStop reason;
  const LookupStopped(this.reason);
}

/// What can be downloaded for a game. The names are saved: never change them.
enum ArtKind {
  covers('boxart'),
  details(null),
  screenshots('screenshot'),
  titleScreens('title'),
  boxes3d('box3d'),
  media('media'),
  fanArt('fanart'),
  logos('marquee');

  /// Its key in [ScrapedGame.images]; null for what isn't a picture.
  final String? image;
  const ArtKind(this.image);
}

/// A picture's address and the name to keep it under.
typedef OnlinePicture = ({Uri url, String file});

/// A game found online. Either part may take the site another lookup, and
/// throw [LookupStopped], so ask only for what is wanted.
typedef OnlineGame = ({
  Future<ScrapedGame> Function() details,

  /// The best first. A site can list a picture it then doesn't have, so take
  /// the first one that comes.
  Future<List<OnlinePicture>> Function(ArtKind kind) pictures,
});

/// One cover a site has for a game, for the user to choose from.
typedef FoundCover = ({
  String site,
  String title,

  /// The site's short name for where this box was sold, "us" or "jp".
  String? region,
  Uri url,
  String file,
});

/// A website RARM looks games up on. Its [find] and [picture] throw
/// [LookupStopped] when no other game can be looked up either.
abstract class ArtworkSite {
  /// Saved with every downloaded game, like a frontend's id. Never change it.
  String get id;

  /// RARM console id -> the site's own numbers for it. Arcade is left out: its
  /// files have short codes for names, which can't be checked against a title.
  Map<int, List<int>> get consoles;

  /// Whether RARM may ask it at all: it has its key, or the user signed in.
  bool get ready;

  /// Whether it has this [kind] for any game at all.
  bool offers(ArtKind kind) => true;

  /// Lookups left, null until known.
  int? get lookupsLeft;

  bool get canAsk => ready && lookupsLeft != 0;

  Future<void> checkLimit();

  /// The game called exactly [title] on [consoleId], or the one a site that
  /// knows files has the ROM with this [md5] under. Else null. A near match is no
  /// match: a wrong cover is worse than none.
  Future<OnlineGame?> find(String title, int consoleId, {String? md5});

  /// The covers of every game that could be [title], the likeliest first. For
  /// the user to pick from, so near matches are welcome.
  Future<List<FoundCover>> covers(String title, int consoleId);

  /// The picture at [url], or null when it isn't there.
  Future<List<int>?> picture(Uri url);
}

Map<String, dynamic> jsonMap(Object? json) =>
    json is Map<String, dynamic> ? json : const {};
List<dynamic> jsonList(Object? json) => json is List ? json : const [];
String? jsonText(Object? json) {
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
final _edition = RegExp(r'(nintendo )?switch 2 edition$');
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
    .replaceFirst(_edition, '')
    .replaceAll(_notALetter, '');
