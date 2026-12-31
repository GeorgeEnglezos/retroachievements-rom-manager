import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/services/rom_name.dart';

void main() {
  test('bareExtension lowercases and drops the dot', () {
    expect(bareExtension('a/Game.ISO'), 'iso');
    expect(bareExtension('Game.nkit.iso'), 'iso');
    expect(bareExtension('noext'), '');
  });

  group('cleanRomName', () {
    test('drops the extension', () {
      expect(cleanRomName('Some Game.iso'), 'Some Game');
    });
    test('strips parenthesised and bracketed tags', () {
      expect(cleanRomName('Some Game (USA) (Rev 1) [!].bin'), 'Some Game');
    });
    test('strips nested, curly and unpaired brackets', () {
      expect(cleanRomName('Some Game (Hack (v2) by X) [T-En] {alt}.gba'),
          'Some Game');
      expect(cleanRomName('Some Game (Fix) ((Select).gba'), 'Some Game');
    });
    test('collapses underscores and stray dots to spaces', () {
      expect(cleanRomName('Some_Game.Title.chd'), 'Some Game Title');
    });
    test('trims a disc suffix', () {
      expect(cleanRomName('Some Game (Disc 1).chd'), 'Some Game');
    });
    test('collapses repeated whitespace', () {
      expect(cleanRomName('Some   Game.iso'), 'Some Game');
    });
  });

  test('lookupTitle drops what dumpers add, and nothing of a title', () {
    for (final (file, title) in [
      ('Racer X (EUR) decrypted.cci', 'Racer X'),
      ('Racer X-Europe-Multi8 Decrypted.cci', 'Racer X'),
      ('Racer 7 Update v1.1 (USA) Decrypted.cia', 'Racer 7'),
      ('Racer Moon v1.2 (RF) Decrypted.cia', 'Racer Moon'),
      ('Racer Sun EUR Multi8-(Retail)-Decrypted.cci', 'Racer Sun'),
      ('Racer - 2.1.0 Update (EUR).cia', 'Racer'),
      ('Racer Update 2.2.0 Uncensored (EUR) (Patch)-decrypted.cia', 'Racer'),
      ('0004000000030800 Racer 7 (CTR-P-AAAA) (v2.4.0).legit.cia', 'Racer 7'),
      ('~Hack~ Racer 64 - Night.z64', 'Racer 64 - Night'),
      ('~Demo~ ~Homebrew~ Racer.gbc', 'Racer'),
      ('Racer - Dawn - Updaste v1.1 (EUR) ENC.cia', 'Racer - Dawn'),
      ('Racer 2 EUR.chd', 'Racer 2'),
      // Real titles that end like a dump's details.
      ('Racer USA.z64', 'Racer USA'),
      ('Super Racer World.sfc', 'Super Racer World'),
      ('Racer V2.iso', 'Racer V2'),
      ('Retail.iso', 'Retail'),
    ]) {
      expect(lookupTitle(file), title, reason: file);
    }
  });

  test('tells updates and hacks from games', () {
    expect(isAddOn('Racer Updaste v1.1 (EUR).cia'), isTrue);
    expect(isAddOn('Racer (USA) DLC.cia'), isTrue);
    expect(isAddOn('Updating Racer.cia'), isFalse);
    expect(isTaggedHack('Racer (U) [C][!] [Hack] [Night].gbc'), isTrue);
    expect(isTaggedHack('Hack Racer (U).gbc'), isFalse);
  });

  test('raTitles gives each title without its marks', () {
    expect(raTitles('~Hack~ Racer Gold | Racer Silver [Subset - Bonus]'),
        ['Racer Gold', 'Racer Silver']);
    expect(raTitles('~Hack~'), isEmpty);
  });
}
