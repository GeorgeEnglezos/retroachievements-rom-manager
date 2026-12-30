import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/models/rom_result.dart';

void main() {
  group('RomResult', () {
    test('heroArt prefers an in-game screenshot over the title screen and box art',
        () {
      final r = RomResult(filePath: 'snes/x.sfc', fileName: 'x.sfc')
        ..imageBoxArt = '/Images/box.png'
        ..imageTitle = '/Images/title.png'
        ..imageIngame = '/Images/ingame.png';
      expect(r.heroArt, '/Images/ingame.png');
    });

    test('heroArt falls back to the title screen, then box art', () {
      final r = RomResult(filePath: 'snes/x.sfc', fileName: 'x.sfc')
        ..imageBoxArt = '/Images/box.png'
        ..imageTitle = '/Images/title.png';
      expect(r.heroArt, '/Images/title.png');

      r.imageTitle = null;
      expect(r.heroArt, '/Images/box.png');
    });
  });
}
