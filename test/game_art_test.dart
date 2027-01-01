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

  test('follows the order, a downloaded picture before RetroAchievements', () {
    final game = scraped({
      'miximage': 'mix.png',
      'video': 'v.mp4',
      'media': 'disc.png',
      'boxart': 'box.png',
    });
    expect(art(game, GameArt.values),
        ['/icon', 'disc.png', 'box.png', '/box', '/game', 'mix.png']);
    expect(
        art(game, const [GameArt.screenshot, GameArt.cover]).take(3),
        ['/game', 'box.png', '/box']);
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
}
