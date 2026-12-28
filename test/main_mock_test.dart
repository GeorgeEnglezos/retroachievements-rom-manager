import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:rarm/models/system_data.dart';
import 'package:rarm/services/library.dart';

import '../tool/demo/demo_paths.dart';
import '../tool/demo/main_mock.dart';

// The screenshot launcher must never put the real name on screen, show
// another maker's unlocks or write the real data; these pin that down against a
// fake RA and a fake app folder.
void main() {
  late List<Uri> sent;
  late MockClient client;

  setUp(() {
    sent = [];
    final ra = MockClient((req) async {
      sent.add(req.url);
      final body = switch (req.url.path) {
        '/API/API_GetUserProfile.php' => {
          'User': 'RealName',
          'UserPic': '/UserPic/RealName.png',
        },
        '/API/API_GetAchievementsEarnedBetween.php' => [
          {'Title': 'Sony one', 'ConsoleName': 'PlayStation 2'},
          {'Title': 'Other one', 'ConsoleName': 'Game Boy Advance'},
        ],
        '/API/API_GetUserCompletionProgress.php' => {
          'Total': 2,
          'Results': [
            {'GameID': 1, 'ConsoleName': 'PlayStation Portable'},
            {'GameID': 2, 'ConsoleName': 'Nintendo DS'},
          ],
        },
        _ => {'ok': true},
      };
      return http.Response(jsonEncode(body), 200);
    });
    client = MockClient(aliasedRa(network: ra, realName: 'RealName'));
  });

  Uri api(String path) => Uri.https('retroachievements.org', path, {
    'z': fakeName,
    'y': 'key',
    'u': fakeName,
  });

  test('saves land in a copy, never in the real data', () async {
    final tmp = await Directory.systemTemp.createTemp('rarm_mock_test');
    addTearDown(() => tmp.delete(recursive: true));
    final before = PathProviderPlatform.instance;
    addTearDown(() => PathProviderPlatform.instance = before);
    // Stands in for the real app's folder: without the redirect, saves go here.
    PathProviderPlatform.instance = DemoPaths(p.join(tmp.path, 'real'));
    final real = Directory(p.join(tmp.path, 'real', 'support'));
    final realFile = File(p.join(real.path, 'data', 'systems', 'x.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync(
        jsonEncode({'systemId': 'x', 'systemPath': 'roms/psx', 'games': []}),
      );
    File(p.join(real.path, 'shared_preferences.json')).writeAsStringSync('{}');
    final original = realFile.readAsStringSync();
    final scratch = Directory(p.join(tmp.path, 'scratch'));

    useCopyOfAppData(real, scratch);
    final library = Library();
    final SystemData data = await library.load('roms/psx');
    expect(data.systemId, 'x', reason: 'the copy holds the real library');
    await library.save(data.copyWith(consoleId: 12));

    expect(realFile.readAsStringSync(), original);
    final copy = p.join(scratch.path, 'support');
    expect(
      File(p.join(copy, 'data', 'systems', 'x.json')).readAsStringSync(),
      contains('"consoleId":12'),
    );
    expect(File(p.join(copy, 'shared_preferences.json')).existsSync(), isFalse);
  });

  test('asks RA as the real user', () async {
    await client.get(api('/API/API_GetGameInfoAndUserProgress.php'));
    expect(sent.single.queryParameters['u'], 'RealName');
    expect(sent.single.queryParameters['z'], 'RealName');
  });

  test('profile shows the fake name and a drawn avatar', () async {
    final res = await client.get(api('/API/API_GetUserProfile.php'));
    expect(res.body, isNot(contains('RealName')));
    final pic = jsonDecode(res.body)['UserPic'] as String;
    final avatar = await client.get(
      Uri.parse('https://media.retroachievements.org$pic'),
    );
    expect(avatar.bodyBytes.take(4), [0x89, 0x50, 0x4E, 0x47]);
    expect(sent.where((u) => u.path.startsWith('/UserPic/')), isEmpty);
  });

  test('unlocks and completion keep only the shown maker', () async {
    final unlocks = jsonDecode(
      (await client.get(api('/API/API_GetAchievementsEarnedBetween.php'))).body,
    );
    expect([for (final u in unlocks) u['Title']], ['Sony one']);
    final done = jsonDecode(
      (await client.get(api('/API/API_GetUserCompletionProgress.php'))).body,
    );
    expect([for (final g in done['Results']) g['GameID']], [1]);
  });
}
