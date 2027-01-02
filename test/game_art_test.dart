import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/models/rom_result.dart';
import 'package:rarm/models/scraped_game.dart';
import 'package:rarm/services/pref_keys.dart';
import 'package:rarm/services/game_art.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final rom = RomResult(filePath: 'a.gb', fileName: 'a.gb')
    ..status = RomStatus.supported
    ..imageIcon = '/icon'
    ..imageBoxArt = '/box'
    ..imageIngame = '/game';

  List<String> art(ScrapedGame? scraped, List<GameArt> order) => [
        for (final a in gameArt(rom, scraped, order)) a.file ?? a.raPath!,
      ];

  ScrapedGame scraped(Map<String, String> images) =>
      ScrapedGame(romPath: 'a.gb', title: 'A', images: images);

  test('follows the order, RetroAchievements first only for the cover', () {
    final game = scraped({
      'miximage': 'mix.png',
      'video': 'v.mp4',
      'media': 'disc.png',
      'boxart': 'box.png',
    });
    expect(art(game, GameArt.values),
        ['/icon', 'disc.png', '/box', 'box.png', '/game', 'mix.png']);
    expect(
        art(game, const [GameArt.screenshot, GameArt.cover]).take(3),
        ['/game', '/box', 'box.png']);
    expect(art(null, const [GameArt.logo, GameArt.cover]), ['/box']);
  });

  test('the picked icon comes first, a file or one of RetroAchievements', () {
    final game = scraped({
      'chosen': 'mine.png',
      'fanart': 'fan.png',
      'icon': 'fan.png',
    });
    // Shown once, though it is there under two names.
    expect(art(game, GameArt.values),
        ['fan.png', 'mine.png', '/icon', '/box', '/game']);
    expect(art(scraped({'icon': 'ra:/game'}), GameArt.values),
        ['/game', '/icon', '/box']);
  });

  test('a banner takes a screenshot or fan art, the first in the order', () {
    List<String> wide(List<GameArt> order) => [
          for (final a in wideArt(rom, scraped({'fanart': 'fan.png'}), order))
            a.file ?? a.raPath!,
        ];
    expect(wide(GameArt.values), ['/game', 'fan.png', '/box']);
    expect(wide(const [GameArt.fanArt, GameArt.logo, GameArt.screenshot]),
        ['fan.png', '/game', '/box']);
  });

  test('a moved order is kept, and bad or missing names do no harm', () async {
    SharedPreferences.setMockInitialValues({
      PrefKeys.shortcutArtOrder: ['logo', 'gone', 'cover'],
    });
    final order = GameArtOrder();
    await order.init();
    expect(order.value.take(2), [GameArt.logo, GameArt.cover]);
    expect(order.value.toSet(), GameArt.values.toSet());

    await order.move(0, 2);
    final again = GameArtOrder();
    await again.init();
    expect(again.value, order.value);
    expect(again.value[2], GameArt.logo);
  });

  group('a type of picture chosen for a section of Home', () {
    List<String> of(GamePicture type, ScrapedGame? scraped,
            [RomResult? game]) =>
        [
          for (final a in artOfType(type, game ?? rom, scraped))
            a.file ?? a.raPath!,
        ];
    final bare = RomResult(filePath: 'b.gb', fileName: 'b.gb');

    test('gives that type only, the best first', () {
      final game = scraped({
        'chosen': 'mine.png',
        'boxart': 'box.png',
        'box3d': '3d.png',
        'support': 'cart.png',
        'media': 'disc.png',
        'screenshot': 'shot.png',
        'title': 'title.png',
        'marquee': 'logo.png',
        'fanart': 'fan.png',
      });
      // The cover the user picked still comes first among box art.
      expect(of(GamePicture.boxArt, game), ['mine.png', '/box', 'box.png']);
      expect(of(GamePicture.box3d, game), ['3d.png']);
      expect(of(GamePicture.media, game), ['cart.png', 'disc.png']);
      expect(of(GamePicture.screenshot, game), ['shot.png', '/game']);
      expect(of(GamePicture.titleScreen, game), ['title.png']);
      expect(of(GamePicture.logo, game), ['logo.png']);
      expect(of(GamePicture.fanArt, game), ['fan.png']);
      expect(of(GamePicture.icon, game), ['/icon']);
      expect(of(GamePicture.icon, scraped({'icon': 'pick.png'})),
          ['pick.png', '/icon']);
    });

    test('is empty for a game without it, which then shows as before', () {
      expect(of(GamePicture.logo, null), isEmpty);
      expect(of(GamePicture.box3d, scraped({'boxart': 'box.png'})), isEmpty);
      // A game RetroAchievements does not know has only what was downloaded.
      for (final type in GamePicture.values) {
        expect(of(type, null, bare), isEmpty, reason: type.name);
      }
      expect(of(GamePicture.media, scraped({'media': 'disc.png'}), bare),
          ['disc.png']);
      expect(
          GamePicture.values.where((t) => t.whole),
          [GamePicture.box3d, GamePicture.media, GamePicture.logo]);
    });

    test('only the types some game has a picture of are offered', () {
      final store = {
        'b.gb': scraped({'support': 'cart.png'}),
      };
      expect(availablePictures([bare], (path) => store[path]),
          {GamePicture.media});
      expect(
          availablePictures([bare, rom], (path) => store[path]),
          {
            GamePicture.media,
            GamePicture.boxArt,
            GamePicture.screenshot,
            GamePicture.icon,
          });
      expect(availablePictures(const [], (_) => null), isEmpty);
    });
  });
}
