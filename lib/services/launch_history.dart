import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'member_key.dart';
import 'pref_keys.dart';

/// What is known of the games started from this app, by file path: a file's
/// path is all a launch knows, and it stays the same when the game is
/// matched later.
@immutable
class Launches {
  /// How often each file was started. Never lowered.
  final Map<String, int> counts;

  /// When each file was started last.
  final Map<String, DateTime> last;

  /// The latest starts, the newest first, at most [LaunchHistory.limit].
  final List<({String path, DateTime at})> starts;

  const Launches({
    this.counts = const {},
    this.last = const {},
    this.starts = const [],
  });

  bool get isEmpty => counts.isEmpty;
}

/// Keeps [Launches]. Saved as `{"games": {path: {"n": starts, "last": ms}},
/// "starts": [{"p": path, "t": ms}]}`.
// ponytail: no session length. Every launch is handed over or detached, so
// the app never sees a game end. A start can get a "d" once one is measured.
class LaunchHistory extends ChangeNotifier {
  LaunchHistory._();
  static final LaunchHistory instance = LaunchHistory._();

  static const limit = 1000;

  Launches? _mem;

  /// Forgets what is in memory, after a data wipe and between tests.
  void clear() => _mem = null;

  Future<Launches> load() async {
    if (_mem case final mem?) return mem;
    final raw = (await SharedPreferences.getInstance())
        .getString(PrefKeys.launchHistory);
    final counts = <String, int>{};
    final last = <String, DateTime>{};
    final starts = <({String path, DateTime at})>[];
    try {
      if (jsonDecode(raw ?? '{}') case final Map saved) {
        if (saved['games'] case final Map games) {
          for (final e in games.entries) {
            if ((e.key, e.value)
                case (
                  final String path,
                  {'n': final int n, 'last': final int at}
                ) when n > 0) {
              counts[path] = n;
              last[path] = DateTime.fromMillisecondsSinceEpoch(at);
            }
          }
        }
        if (saved['starts'] case final List list) {
          for (final s in list.take(limit)) {
            if (s case {'p': final String path, 't': final int at}) {
              starts.add(
                  (path: path, at: DateTime.fromMillisecondsSinceEpoch(at)));
            }
          }
        }
      }
    } on FormatException {
      // A broken record starts over.
    }
    return _mem = Launches(counts: counts, last: last, starts: starts);
  }

  /// [launch] as it is, with the file at [path] written down as started when
  /// it says the program did start.
  Future<bool> tracking(String path, Future<bool> launch) async {
    final started = await launch;
    if (started) await record(path);
    return started;
  }

  Future<void> record(String path, [DateTime? now]) async {
    final all = await load();
    final at = now ?? DateTime.now();
    await _save(Launches(
      counts: {...all.counts, path: (all.counts[path] ?? 0) + 1},
      last: {...all.last, path: at},
      starts: [(path: path, at: at), ...all.starts.take(limit - 1)],
    ));
  }

  /// Follows files that moved. [renamed] speaks in the keys of unmatched
  /// games, as every store's does.
  Future<void> renameAll(String Function(String key) renamed) async {
    final all = await load();
    if (all.isEmpty) return;
    final prefix = memberKeyFor(gameId: null, filePath: '');
    String moved(String path) => switch (renamed('$prefix$path')) {
          final key when key.startsWith(prefix) => key.substring(prefix.length),
          _ => path,
        };
    // Most moves are of files that were never started.
    if (all.counts.keys.every((path) => moved(path) == path) &&
        all.starts.every((s) => moved(s.path) == s.path)) {
      return;
    }
    final counts = <String, int>{};
    final last = <String, DateTime>{};
    for (final e in all.counts.entries) {
      final to = moved(e.key);
      final at = all.last[e.key]!;
      counts[to] = (counts[to] ?? 0) + e.value;
      if (last[to]?.isAfter(at) != true) last[to] = at;
    }
    await _save(Launches(
      counts: counts,
      last: last,
      starts: [for (final s in all.starts) (path: moved(s.path), at: s.at)],
    ));
  }

  Future<void> _save(Launches all) async {
    _mem = all;
    await (await SharedPreferences.getInstance()).setString(
        PrefKeys.launchHistory,
        jsonEncode({
          'games': {
            for (final e in all.counts.entries)
              e.key: {
                'n': e.value,
                'last': all.last[e.key]!.millisecondsSinceEpoch,
              },
          },
          'starts': [
            for (final s in all.starts)
              {'p': s.path, 't': s.at.millisecondsSinceEpoch},
          ],
        }));
    notifyListeners();
  }
}
