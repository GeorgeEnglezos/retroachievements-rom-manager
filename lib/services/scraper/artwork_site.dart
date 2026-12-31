import '../../models/scraped_game.dart';

/// Why a site can't answer any more lookups for now.
enum LookupStop { limitReached, keyRefused, signInRefused, unreachable }

class LookupStopped implements Exception {
  final LookupStop reason;
  const LookupStopped(this.reason);
}

/// A game found online: its details, and its cover's address and the name to
/// keep it under.
typedef OnlineGame = ({ScrapedGame details, ({Uri url, String file})? cover});

/// A website RARM looks games up on. Its [find] and [cover] throw
/// [LookupStopped] when no other game can be looked up either.
abstract class ArtworkSite {
  /// Saved with every downloaded game, like a frontend's id. Never change it.
  String get id;

  /// RARM console id -> the site's own numbers for it. Arcade is left out: its
  /// files have short codes for names, which can't be checked against a title.
  Map<int, List<int>> get consoles;

  /// Whether RARM may ask it at all: it has its key, or the user signed in.
  bool get ready;

  /// Lookups left, null until known.
  int? get lookupsLeft;

  bool get canAsk => ready && lookupsLeft != 0;

  Future<void> checkLimit();

  /// The game called exactly [title] on [consoleId], or null. A near match is
  /// no match: a wrong cover is worse than none.
  Future<OnlineGame?> find(String title, int consoleId);

  /// The picture at [url], or null when it isn't there.
  Future<List<int>?> cover(Uri url);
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
