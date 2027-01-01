import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/models/scraped_game.dart';
import 'package:rarm/services/scraper/scraped_store.dart';

void main() {
  const rom = '/roms/psx/racer.zip';
  late Directory dir;
  late ScrapedStore store;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('ss');
    store = ScrapedStore(baseDir: dir);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<ScrapedStore> reopened() async {
    final again = ScrapedStore(baseDir: dir);
    await again.load();
    return again;
  }

  test('finds a ROM whatever the case of its path, and survives a restart',
      () async {
    await store.putAll({
      'gamelist': [
        const ScrapedGame(
            romPath: '/roms/psx/Racer.zip', title: 'Racer', players: '2')
      ],
    });
    expect(store.get(rom)?.title, 'Racer');
    expect((await reopened()).get(rom)?.players, '2');
    expect(store.get('/nope'), isNull);
  });

  test('downloaded pictures are found after moving to another computer',
      () async {
    const away = {
      'boxart': r'C:\Users\someone\RARM\data\thegamesdb\a 1.png',
      'title': '/home/someone/rarm/data/thegamesdb/b.png',
      'logo': '/roms/psx/media/logo.png',
    };
    await store.putAll({
      'gamelist': [const ScrapedGame.untitled(rom, images: away)],
    });
    String here(String name) => p.join(dir.path, 'data', 'thegamesdb', name);
    expect((await reopened()).get(rom)?.images, {
      'boxart': here('a 1.png'),
      'title': here('b.png'),
      'logo': away['logo'],
    });
  });

  test('apps fill each other\'s gaps, the more trusted one winning', () async {
    // The less trusted app first: the order of importing must not matter.
    await store.putAll({
      'retroarch': [
        const ScrapedGame.untitled(rom,
            images: {'boxart': 'ra.png', 'title': 'ra-title.png'})
      ],
    });
    await store.putAll({
      'gamelist': [
        const ScrapedGame(
            romPath: rom, title: 'Racer', images: {'boxart': 'sk.png'})
      ],
    });
    for (final s in [store, await reopened()]) {
      expect(s.get(rom)?.title, 'Racer');
      expect(s.get(rom)?.images,
          {'boxart': 'sk.png', 'title': 'ra-title.png'});
    }
  });

  test('importing from an app again updates it without losing the rest',
      () async {
    await store.putAll({
      'es-de': [
        const ScrapedGame(romPath: rom, title: 'Old', developer: 'Acme')
      ],
    });
    await store.putAll({
      'es-de': [const ScrapedGame(romPath: rom, title: 'New')],
    });
    expect(store.get(rom)?.title, 'New');
    expect(store.get(rom)?.developer, 'Acme');
  });

  test('knows whether an app was imported before', () async {
    const game = ScrapedGame.untitled(rom);
    await store.putAll({'retroarch': [game]});
    final again = await reopened();
    expect(await again.hasAll('retroarch', [game]), isTrue);
    expect(await again.hasAll('es-de', [game]), isFalse);
    expect(
        await again.hasAll(
            'retroarch', [game, const ScrapedGame.untitled('new.sfc')]),
        isFalse);
  });

  // Files written up to 0.1.0, which backups can also hold.
  test('reads the old file, one plain game per ROM', () async {
    File(p.join(dir.path, 'data', 'scraped.json'))
      ..createSync(recursive: true)
      ..writeAsStringSync(jsonEncode({
        p.normalize(rom): {
          'romPath': rom,
          'title': 'Racer',
          'images': {'boxart': 'old.png'},
        },
      }));
    await store.putAll({
      'retroarch': [
        const ScrapedGame.untitled(rom,
            images: {'boxart': 'ra.png', 'screenshot': 'snap.png'})
      ],
    });
    expect((await reopened()).get(rom)?.title, 'Racer');
    expect(store.get(rom)?.images,
        {'boxart': 'old.png', 'screenshot': 'snap.png'});
  });
}
