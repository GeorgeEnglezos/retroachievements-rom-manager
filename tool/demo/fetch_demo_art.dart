import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:rarm/services/credentials.dart';
import 'package:rarm/services/ra_service.dart';
import 'package:rarm/services/scraper/rom_path_key.dart';

import 'export_demo_data.dart' show isBlocked;

/// Completes the PlayStation systems of `demo_library.json`, the ones the phone
/// demo shows, so no game on screen lacks a picture. A scan stores only a
/// game's icon; its box art, screenshots and achievements arrive when you open
/// it, and the demo has no network to fetch them from. Run it after
/// `export_demo_data.dart`:
///
///   flutter run -d windows --profile -t tool/demo/fetch_demo_art.dart
///
/// Matched games come from RetroAchievements with your saved login, one
/// throttled request each. The rest get their imported cover, copied to
/// `tool/demo/covers`; a game with neither is left out of the demo.
const _folders = {'psp', 'psx', 'ps2', 'ps3'};

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final creds = await savedCredentials();
  if (creds == null) {
    stdout.writeln('DONE: no saved RetroAchievements login');
    exit(1);
  }
  final ra = RaService(username: creds.$1, apiKey: creds.$2);

  final file = File(p.join('tool', 'demo', 'demo_library.json'));
  final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  final covers = Directory(p.join('tool', 'demo', 'covers'))
    ..createSync(recursive: true);
  final imported = _importedCovers();

  final fetched = <int, (Map<String, dynamic>, Map<String, dynamic>)>{};
  var failed = 0;
  final dropped = <String>[];
  for (final s in (data['systems'] as List).cast<Map<String, dynamic>>()) {
    if (!_folders.contains(s['folder'])) continue;
    final keep = <Map<String, dynamic>>[];
    for (final g in (s['games'] as List).cast<Map<String, dynamic>>()) {
      final info = g['gameInfo'] as Map<String, dynamic>?;
      if (info == null) {
        final cover = _saveCover(imported[g['fileName']], covers);
        if (cover == null) {
          dropped.add(g['fileName'] as String);
          continue;
        }
        g['cover'] = cover;
      } else if (info['imageIngame'] == null) {
        final id = info['gameId'] as int;
        try {
          if (!fetched.containsKey(id)) {
            final (i, u) = await ra.getGameInfoAndUserProgress(id);
            fetched[id] = (i.toJson(), u.toJson());
          }
          g['gameInfo'] = fetched[id]!.$1;
          g['progress'] = fetched[id]!.$2;
        } catch (_) {
          failed++;
        }
      }
      // The publisher is only known now, so the franchise filter runs again.
      // Image 1 or 2 is RetroAchievements' own "no image" placeholder.
      final icon = (g['gameInfo'] as Map?)?['imageIcon'] as String? ?? '';
      if (isBlocked(g) || RegExp(r'/00000[12]\.png$').hasMatch(icon)) {
        dropped.add(g['fileName'] as String);
        continue;
      }
      keep.add(g);
    }
    s['games'] = keep;
  }
  file.writeAsStringSync(const JsonEncoder.withIndent(' ').convert(data));
  stdout.writeln(
    'DONE: fetched ${fetched.length}, failed $failed, dropped $dropped',
  );
  exit(0);
}

/// File name -> cover path, from the artwork the real app has imported.
Map<String, String> _importedCovers() {
  final file = File(
    p.join(
      Platform.environment['APPDATA']!,
      'com.georgeenglezos',
      'RA ROM Manager',
      'data',
      'scraped.json',
    ),
  );
  if (!file.existsSync()) return const {};
  final all = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  return {
    for (final g in all.values.cast<Map<String, dynamic>>())
      if ((g['images'] as Map?)?['boxart'] case final String art)
        p.basename(g['romPath'] as String): art,
  };
}

/// Saves a phone-sized copy of [source] in [dir] and returns its file name.
String? _saveCover(String? source, Directory dir) {
  if (source == null || !File(source).existsSync()) return null;
  // Skraper's plain front cover, when it has one, sits in a sibling folder.
  final front = File(
    p.join(p.dirname(p.dirname(source)), 'box2dfront', p.basename(source)),
  );
  final hasFront = front.existsSync();
  var art = img.decodeImage(
    (hasFront ? front : File(source)).readAsBytesSync(),
  );
  if (art == null) return null;
  // Its 800x600 collage reads badly in a square tile, so keep only the part of
  // the screenshot that the box, disc and logo leave free.
  if (!hasFront && art.width == 800 && art.height == 600) {
    art = img.copyCrop(art, x: 290, y: 5, width: 400, height: 295);
  }
  final name = '${romPathKey(source).hashCode.toUnsigned(32)}.jpg';
  File(p.join(dir.path, name)).writeAsBytesSync(
    img.encodeJpg(
      art.width > 600 ? img.copyResize(art, width: 600) : art,
      quality: 88,
    ),
  );
  return name;
}
