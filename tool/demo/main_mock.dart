import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:rarm/main.dart' as app;
import 'package:rarm/services/console_map.dart';
import 'package:rarm/services/pref_keys.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'demo_paths.dart';

/// Screenshot mode on your real library: the normal app and data, narrowed to
/// one manufacturer's systems and shown under a fake RetroAchievements name.
/// Windows only. From the repo root:
///
///   flutter run -d windows --profile -t tool/demo/main_mock.dart
///
/// `--dart-define=ONLY=Nintendo` picks another manufacturer (the names are
/// ConsoleMap's), `ONLY=` shows everything, and `DEMO_WIZARD=true` opens the
/// first-run wizard. `MASTER_ALL=true` reports every game you open as fully
/// mastered, to preview the detail dialog's mastery pulse. Profile mode runs as
/// smoothly as a release.
///
/// Settings are a copy held in memory and app data (scans, caches, API key) is
/// a copy under `C:\Users\Public\RARM Mock`, redone each launch, so nothing
/// saved here reaches the real files. ROM files are the real ones, so avoid
/// destructive actions. RA calls still go to the real site under your real name;
/// only the name, avatar and other systems' unlocks are swapped out of what
/// comes back. Close the real app first; only one instance runs.
const fakeName = 'PixelPilgrim';
const only = String.fromEnvironment('ONLY', defaultValue: 'Sony');
const masterAll = bool.fromEnvironment('MASTER_ALL');

/// Whether a console, by RA's console name, belongs to the [only] maker.
bool shownConsole(String? consoleName) =>
    only.isEmpty ||
    ConsoleMap.manufacturerForId(
          ConsoleMap.consoleNames.entries
              .where((e) => e.value == consoleName)
              .firstOrNull
              ?.key,
        ) ==
        only;

Future<void> main() async {
  final base = p.join(
    Platform.environment['APPDATA']!,
    'com.georgeenglezos',
    'RA ROM Manager',
  );
  useCopyOfAppData(
    Directory(base),
    Directory(
      p.join(
        Platform.environment['PUBLIC'] ?? Directory.systemTemp.path,
        'RARM Mock',
      ),
    ),
  );
  final real =
      jsonDecode(
            File(p.join(base, 'shared_preferences.json')).readAsStringSync(),
          )
          as Map<String, dynamic>;
  final prefs = {
    for (final e in real.entries)
      e.key.replaceFirst('flutter.', ''): e.value is List
          ? (e.value as List).cast<String>()
          : e.value,
  };
  final realName = prefs[PrefKeys.raUsername] as String;

  // Hide every other manufacturer's folders through the app's own
  // ignored-folders filter.
  if (only.isNotEmpty) {
    final roots = prefs[PrefKeys.libraryFolders] as List<String>? ??
        [prefs[PrefKeys.lastFolder] as String];
    final hidden = [
      for (final root in roots)
        for (final d in Directory(root).listSync().whereType<Directory>())
        if (ConsoleMap.manufacturerForId(
              ConsoleMap.idForFolder(p.basename(d.path)),
            ) !=
            only)
          p.basename(d.path),
    ];
    prefs['ignored_folders'] = [
      prefs['ignored_folders'] as String? ?? '',
      ...hidden,
    ].join(', ');
  }
  // Paths under the home folder (emulators, playlists) carry the Windows user
  // name; stored as plain text and as JSON inside other prefs.
  final home = Platform.environment['USERPROFILE']!;
  const neutral = r'C:\Users\Player';
  String hide(String v) => v
      .replaceAll(home, neutral)
      .replaceAll(
        home.replaceAll(r'\', r'\\'),
        neutral.replaceAll(r'\', r'\\'),
      );
  for (final k in prefs.keys.toList()) {
    final v = prefs[k];
    if (v is String) prefs[k] = hide(v);
    if (v is List<String>) prefs[k] = [for (final e in v) hide(e)];
  }
  prefs[PrefKeys.raUsername] = fakeName;
  prefs[PrefKeys.setupDone] = !const bool.fromEnvironment('DEMO_WIZARD');
  // Drop the cached real avatar and unlock history; both refetch through the
  // client below.
  prefs
    ..remove(PrefKeys.raAvatarPath)
    ..remove(PrefKeys.raAvatarVersion)
    ..remove('recent_unlocks_cache');
  // The in-memory store is meant for tests; here it keeps the real settings
  // file untouched.
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues(prefs.cast<String, Object>());

  // Created outside the zone below, so it stays a real network client.
  final handle = aliasedRa(network: http.Client(), realName: realName);
  http.runWithClient(app.main, () => MockClient(handle));
}

/// Points every app file write at a fresh copy of [real] under [scratch], so
/// nothing the mock saves, faked unlocks included, reaches the real data.
void useCopyOfAppData(Directory real, Directory scratch) {
  if (scratch.existsSync()) scratch.deleteSync(recursive: true);
  for (final f in real.listSync(recursive: true, followLinks: false)) {
    if (f is! File) continue;
    final name = p.relative(f.path, from: real.path);
    // Settings live in memory, and that file carries the real name.
    if (name == 'shared_preferences.json' || p.split(name).first == 'logs') {
      continue;
    }
    final to = p.join(scratch.path, 'support', name);
    Directory(p.dirname(to)).createSync(recursive: true);
    f.copySync(to);
  }
  _useFrontCovers(File(p.join(scratch.path, 'support', 'data', 'scraped.json')));
  PathProviderPlatform.instance = DemoPaths(scratch.path);
}

/// Listings prefer Skraper's disc shot, which fills a grid tile badly, so the
/// copy drops it and uses the plain front cover where Skraper has one.
void _useFrontCovers(File scraped) {
  if (!scraped.existsSync()) return;
  final games = jsonDecode(scraped.readAsStringSync()) as Map<String, dynamic>;
  for (final g in games.values) {
    final images = (g as Map)['images'] as Map?;
    if (images == null) continue;
    images.remove('support');
    if (images['boxart'] case final String art) {
      final front = p.join(
        p.dirname(p.dirname(art)),
        'box2dfront',
        p.basename(art),
      );
      if (File(front).existsSync()) images['boxart'] = front;
    }
  }
  scraped.writeAsStringSync(jsonEncode(games));
}

/// Passes every request to [network], asking RA as [realName] wherever the
/// app asks as [fakeName], and scrubs the answers: the profile names the fake
/// user with a drawn avatar, and unlock and completion lists keep only
/// [shownConsole] games.
Future<http.Response> Function(http.Request) aliasedRa({
  required http.Client network,
  required String realName,
}) => (req) async {
  var url = req.url;
  if (url.path.startsWith('/UserPic/$fakeName')) {
    return http.Response.bytes(
      _avatar(),
      200,
      headers: {'content-type': 'image/png'},
    );
  }
  if (url.queryParameters.values.contains(fakeName)) {
    url = url.replace(
      queryParameters: {
        for (final e in url.queryParameters.entries)
          e.key: e.value == fakeName ? realName : e.value,
      },
    );
  }
  final res = await network.get(url, headers: req.headers);
  if (!url.path.startsWith('/API/') || res.statusCode != 200) return res;

  Object? body = jsonDecode(res.body);
  switch (url.path) {
    case '/API/API_GetUserProfile.php':
      body = {
        ...body as Map,
        'User': fakeName,
        'UserPic': '/UserPic/$fakeName.png',
      };
    case '/API/API_GetAchievementsEarnedBetween.php':
      body = [
        for (final a in body as List)
          if (shownConsole(a['ConsoleName'] as String?)) a,
      ];
    case '/API/API_GetUserCompletionProgress.php':
      final results = [
        for (final g in (body as Map)['Results'] as List)
          if (shownConsole(g['ConsoleName'] as String?)) g,
      ];
      body = {...body, 'Results': results, 'Count': results.length};
    case '/API/API_GetGameInfoAndUserProgress.php' when masterAll:
      body = _mastered(body as Map<String, dynamic>);
    default:
      return res;
  }
  return http.Response.bytes(
    utf8.encode(jsonEncode(body)),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );
};

/// [game] with every achievement earned (casual and hardcore) and the
/// mastery award set, as RA would report a finished set.
Map<String, dynamic> _mastered(Map<String, dynamic> game) {
  const when = '2026-01-01 12:00:00';
  final achievements = game['Achievements'];
  return {
    ...game,
    if (achievements is Map)
      'Achievements': {
        for (final e in achievements.entries)
          e.key: {
            ...e.value as Map,
            'DateEarned': when,
            'DateEarnedHardcore': when,
          },
      },
    'NumAwardedToUser': game['NumAchievements'],
    'NumAwardedToUserHardcore': game['NumAchievements'],
    'HighestAwardKind': 'mastered',
    'HighestAwardDate': when,
  };
}

/// Plain initial-on-colour avatar for the fake name.
List<int> _avatar() {
  final image = img.Image(width: 128, height: 128);
  img.fill(image, color: img.ColorRgb8(0x3B, 0x6E, 0xA8));
  img.drawString(
    image,
    fakeName[0],
    font: img.arial48,
    x: 50,
    y: 38,
    color: img.ColorRgb8(255, 255, 255),
  );
  return img.encodePng(image);
}
