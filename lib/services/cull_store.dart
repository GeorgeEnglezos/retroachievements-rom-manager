import 'package:shared_preferences/shared_preferences.dart';

import 'playlist_store.dart';
import 'pref_keys.dart';

const _prefKey = PrefKeys.cullDecided;
const _trashHintKey = 'cull_trash_hint_shown';

enum CullVerdict { keep, trash, favorite }

/// Persists which games the elimination game has decided on, as a set of
/// member keys (see member_key.dart). Trash/favorite verdicts also add the key
/// to the matching playlist.
///
/// The decided set and playlist membership are independent: taking a game out
/// of the Trash playlist by hand does not un-decide it, so it stays out of the
/// deck. Only [undecide] (the deck's undo) or [resetConsole] ("start over")
/// bring a game back.
class CullStore {
  // Shared singleton, same pattern as PlaylistStore: every screen sees the
  // same live decided set.
  CullStore._();
  static final CullStore _instance = CullStore._();
  factory CullStore() => _instance;

  final Set<String> _decided = {};
  bool _loaded = false;

  /// Empties the shared singleton. Used by a data wipe (see
  /// BackupService.clearAll), and by tests between cases.
  void clear() {
    _decided.clear();
    _loaded = false;
  }

  Future<void> _ensureLoaded() async {
    if (_loaded) return;
    final prefs = await SharedPreferences.getInstance();
    _decided.addAll(prefs.getStringList(_prefKey) ?? const []);
    _loaded = true;
  }

  Future<Set<String>> decided() async {
    await _ensureLoaded();
    return Set.of(_decided);
  }

  /// Marks [memberKey] decided and applies the verdict's playlist side effect.
  /// [trashKeys] is every key a trash verdict should move to Trash (one per
  /// disc of a multi-disc set), defaulting to [memberKey] alone; Favorites
  /// always uses [memberKey], the key the card's heart reads.
  ///
  /// Returns the keys this verdict actually added to a playlist, which is what
  /// [undecide] needs to reverse it. Keys already in Trash/Favorites before the
  /// swipe are not in the set, so undoing can't take back a decision the user
  /// made outside the deck.
  Future<Set<String>> decide(String memberKey, CullVerdict verdict,
      {Set<String>? trashKeys}) async {
    await _ensureLoaded();
    _decided.add(memberKey);
    final added = <String>{};
    switch (verdict) {
      case CullVerdict.trash:
        for (final key in trashKeys ?? {memberKey}) {
          if (await PlaylistStore().addMember(trashId, key)) added.add(key);
        }
      case CullVerdict.favorite:
        if (await PlaylistStore().addMember(favoritesId, memberKey)) {
          added.add(memberKey);
        }
      case CullVerdict.keep:
        break;
    }
    await _persist();
    return added;
  }

  /// Reverses one verdict: forgets the decision and removes only the playlist
  /// memberships that verdict added, which [decide] returned as [addedKeys].
  /// The caller (the deck) owns the undo stack, so undo only ever reaches cards
  /// from the run it is showing.
  Future<void> undecide(String memberKey, CullVerdict verdict,
      {Set<String> addedKeys = const {}}) async {
    await _ensureLoaded();
    _decided.remove(memberKey);
    switch (verdict) {
      case CullVerdict.trash:
        for (final key in addedKeys) {
          await PlaylistStore().removeMember(trashId, key);
        }
      case CullVerdict.favorite:
        for (final key in addedKeys) {
          await PlaylistStore().removeMember(favoritesId, key);
        }
      case CullVerdict.keep:
        break;
    }
    await _persist();
  }

  /// Keeps a decision when the game's member key changes.
  Future<void> rename(String from, String to) async {
    await _ensureLoaded();
    if (!_decided.remove(from)) return;
    _decided.add(to);
    await _persist();
  }

  /// [rename] for every key [renamed] changes.
  Future<void> renameAll(String Function(String) renamed) async {
    await _ensureLoaded();
    final keys = _decided.map(renamed).toSet();
    _decided
      ..clear()
      ..addAll(keys);
    await _persist();
  }

  /// "Start over" for one console: forgets the given decisions so the games
  /// re-enter the deck. Playlists are untouched (trashed games stay in Trash).
  Future<void> resetConsole(Iterable<String> memberKeys) async {
    await _ensureLoaded();
    _decided.removeAll(memberKeys);
    await _persist();
  }

  /// True exactly once per install: the deck then tells the user a trashed
  /// game only moves to the Trash playlist, nothing is deleted.
  Future<bool> takeTrashHint() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_trashHintKey) ?? false) return false;
    await prefs.setBool(_trashHintKey, true);
    return true;
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_prefKey, _decided.toList());
  }
}
