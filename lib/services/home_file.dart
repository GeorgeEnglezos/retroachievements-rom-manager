import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/rom_result.dart';
import 'home_content.dart';
import 'home_layout.dart';
import 'member_key.dart';

/// A Home as a file that works in another library: what it points at is named
/// so that it can be found there. A game goes by its RetroAchievements id, or
/// by its file, folder and console; a system by its folder and console; a
/// playlist by its name. The user's own pictures are inside the file. No full
/// path is, since one tells where somebody keeps their games.

/// What says that a file is a Home.
const _marker = 'home';

final _pathKey = memberKeyFor(gameId: null, filePath: '');

/// The last two parts of [path]: the folder and the file.
String _tail(String path) =>
    p.url.join(p.basename(p.dirname(path)), p.basename(path));

int? _consoleOf(String path, HomeContent content) => content.systems
    .where((s) => s.paths.any((folder) => p.isWithin(folder, path)))
    .firstOrNull
    ?.consoleId;

/// [layout] as JSON with [game], [rules] and [section] run over its parts.
Map<String, dynamic> _walk(
  Map<String, dynamic> home, {
  required void Function(Map<String, dynamic>) game,
  required void Function(Map<String, dynamic>) rules,
  required void Function(Map<String, dynamic>) section,
}) {
  void games(Object? j) {
    if (j is Map<String, dynamic>) game(j);
  }

  if (home['header'] case {'game': final g}) games(g);
  if (home['sections'] case final List<dynamic> sections) {
    for (final s in sections.whereType<Map<String, dynamic>>()) {
      games(s['game']);
      if (s['grid'] case {'slots': final List<dynamic> slots}) {
        slots.forEach(games);
      }
      if (s['rules'] case final Map<String, dynamic> r) rules(r);
      section(s);
    }
  }
  return home;
}

/// The contents of the file for [layout], a Home of the library in [content].
Future<String> exportHome(HomeLayout layout, HomeContent content) async {
  final names = <String, String>{};
  final consoles = <String, int>{};
  void playlist(Object? id) {
    final found = content.playlists
        .where((pl) => pl.id == id && !pl.builtin)
        .firstOrNull;
    if (found != null) names[found.id] = found.name;
  }

  final images = <String>{};
  final home = _walk(
    jsonDecode(layout.encode()) as Map<String, dynamic>,
    game: (g) {
      final path = g['path'] as String;
      if (_consoleOf(path, content) case final console?) g['console'] = console;
      g['path'] = _tail(path);
      if ((g['key'] as String).startsWith(_pathKey)) {
        g['key'] = '$_pathKey${g['path']}';
      }
    },
    rules: (r) {
      if (r['systems'] case final List<dynamic> systems) {
        r['systems'] = [
          for (final path in systems.cast<String>()) p.basename(path),
        ];
        for (final path in systems.cast<String>()) {
          final console = content
              .systemsOf(HomeRules(systems: {path}))
              .firstOrNull
              ?.consoleId;
          if (console != null) consoles[p.basename(path)] = console;
        }
      }
      if (r['playlists'] case final List<dynamic> ids) ids.forEach(playlist);
    },
    section: (s) {
      playlist(s['playlist']);
      if (s['image'] case final String path) {
        images.add(path);
        s['image'] = p.basename(path);
      }
    },
  );
  final pictures = <String, String>{};
  for (final path in images) {
    try {
      pictures[p.basename(path)] = base64Encode(await File(path).readAsBytes());
    } on FileSystemException {
      // Gone: the section arrives without its picture.
    }
  }
  return jsonEncode({
    'rarm': _marker,
    ...home,
    if (consoles.isNotEmpty) 'consoles': consoles,
    if (names.isNotEmpty) 'playlists': names,
    if (pictures.isNotEmpty) 'pictures': pictures,
  });
}

/// The Home in [raw], pointing at the games, systems and playlists of
/// [content], and how many of its games are not there. [keepPicture] stores a
/// picture under an extension and gives its path, or null for one that can't
/// be shown. Throws [FormatException] when [raw] is not a Home.
Future<({HomeLayout layout, int missing})> importHome(
  String raw,
  HomeContent content, {
  required Future<String?> Function(List<int> bytes, String extension)
      keepPicture,
}) async {
  final home = jsonDecode(raw);
  if (home is! Map<String, dynamic> ||
      home['rarm'] != _marker ||
      HomeLayout.decode(raw) == null) {
    throw const FormatException('Not a Home');
  }
  final byName = <String, List<RomResult>>{};
  for (final r in content.games) {
    (byName[p.basename(r.filePath).toLowerCase()] ??= []).add(r);
  }
  RomResult? find(Map<String, dynamic> g) {
    final path = g['path'], key = g['key'], console = g['console'];
    final files = path is! String
        ? const <RomResult>[]
        : byName[p.url.basename(path).toLowerCase()] ?? const [];
    return files
            .where((r) =>
                _tail(r.filePath).toLowerCase() ==
                (path as String).toLowerCase())
            .firstOrNull ??
        (key is String
            ? content.gameOf(HomeGame(key: key, path: '', title: ''))
            : null) ??
        // The same file in a folder of another name.
        files
            .where((r) =>
                console is int && _consoleOf(r.filePath, content) == console)
            .firstOrNull;
  }

  final consoles = home['consoles'], names = home['playlists'];
  String playlist(String id) {
    final name = names is Map ? names[id] : null;
    if (name is! String || content.playlists.any((pl) => pl.id == id)) {
      return id;
    }
    return content.playlists
            .where((pl) => pl.name.toLowerCase() == name.toLowerCase())
            .firstOrNull
            ?.id ??
        id;
  }

  final pictures = <String, String?>{};
  if (home['pictures'] case final Map<String, dynamic> files) {
    for (final MapEntry(:key, :value) in files.entries) {
      if (value is! String) continue;
      final extension = p.url.extension(key);
      try {
        pictures[key] = await keepPicture(
          base64Decode(value),
          RegExp(r'^\.\w{1,5}$').hasMatch(extension) ? extension : '',
        );
      } on FormatException {
        // Damaged: the section arrives without it.
      }
    }
  }

  final missing = <Object?>{};
  _walk(
    home,
    game: (g) {
      final rom = find(g);
      if (rom == null) {
        missing.add(g['key']);
      } else {
        g.addAll(HomeGame.of(rom, '${g['title']}').toJson());
      }
    },
    rules: (r) {
      if (r['systems'] case final List<dynamic> systems) {
        r['systems'] = [
          for (final name in systems.whereType<String>())
            ...switch (content.systemsOf(HomeRules(systems: {name}))) {
              // Its folder has another name here.
              [] => [
                  for (final s in content.systems)
                    if (consoles is Map &&
                        s.consoleId != null &&
                        s.consoleId == consoles[name])
                      ...s.paths,
                ],
              final found => [for (final s in found) ...s.paths],
            }.ifEmpty(name),
        ];
      }
      if (r['playlists'] case final List<dynamic> ids) {
        r['playlists'] = [for (final id in ids.whereType<String>()) playlist(id)];
      }
    },
    section: (s) {
      if (s['playlist'] case final String id) s['playlist'] = playlist(id);
      // Only a picture from the file, never a path somebody wrote in it.
      s['image'] = pictures[s['image']];
    },
  );
  return (
    layout: HomeLayout.decode(jsonEncode(home))!,
    missing: missing.length,
  );
}

extension on List<String> {
  /// This, or only [other]: rules without a system would let every game in.
  List<String> ifEmpty(String other) => isEmpty ? [other] : this;
}
