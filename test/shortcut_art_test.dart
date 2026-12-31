import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/models/rom_result.dart';
import 'package:rarm/models/scraped_game.dart';
import 'package:rarm/services/pref_keys.dart';
import 'package:rarm/services/shortcut_art.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final rom = RomResult(filePath: 'a.gb', fileName: 'a.gb')
    ..imageIcon = '/icon'
    ..imageBoxArt = '/box'
    ..imageIngame = '/game';

  List<String> art(ScrapedGame? scraped, List<ShortcutArt> order) => [
        for (final a in shortcutArt(rom, scraped, order)) a.file ?? a.raPath!,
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
    expect(art(game, ShortcutArt.values),
        ['/icon', 'disc.png', 'box.png', '/box', '/game', 'mix.png']);
    expect(
        art(game, const [ShortcutArt.screenshot, ShortcutArt.cover]).take(3),
        ['/game', 'box.png', '/box']);
    expect(art(null, const [ShortcutArt.logo, ShortcutArt.cover]), ['/box']);
  });

  test('a moved order is kept, and bad or missing names do no harm', () async {
    SharedPreferences.setMockInitialValues({
      PrefKeys.shortcutArtOrder: ['logo', 'gone', 'cover'],
    });
    final order = ShortcutArtOrder();
    await order.init();
    expect(order.value.take(2), [ShortcutArt.logo, ShortcutArt.cover]);
    expect(order.value.toSet(), ShortcutArt.values.toSet());

    await order.move(0, 2);
    final again = ShortcutArtOrder();
    await again.init();
    expect(again.value, order.value);
    expect(again.value[2], ShortcutArt.logo);
  });
}
