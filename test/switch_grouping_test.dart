import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/services/switch_grouping.dart';

// Invented titles; the filename *shape* is what these cover, so the bracketed
// ids, versions and dumper tags follow the real layout while the names do not.
const _base = 'Sample Game [0100AAA0BBBC4000][v0][Base][XCI][US].xci';
const _update = 'Sample Game [0100AAA0BBBC4800][v720896][1.12.0][UPD].nsp';
const _dlc = 'Sample Game Sample Game - Bonus Pack [0100AAA0BBBC5001][v0].nsp';

void main() {
  test('title id decides the part', () {
    expect(switchPart(_base), SwitchPart.base);
    expect(switchPart(_update), SwitchPart.update);
    expect(switchPart(_dlc), SwitchPart.dlc);
    // DLC sits at base + 0x1000 + index, so the nibble before the index moves:
    // a base ending C000 has its DLC at D001, D002, …
    expect(switchPart('Third Title Extra Skin [0100AAA0BBBBD002][v0].nsp'),
        SwitchPart.dlc);
  });

  test('base, update and DLC of one title share a group key', () {
    expect(switchGroupKey(_base), '0100AAA0BBBC4000');
    expect(switchGroupKey(_update), switchGroupKey(_base));
    expect(switchGroupKey(_dlc), switchGroupKey(_base));
  });

  test('a different title gets a different key', () {
    expect(switchGroupKey('Second Title [0100DDD0EEEF2000][v0].nsp'),
        isNot(switchGroupKey(_base)));
    // Base ids sit 0x2000 apart, so the neighbouring title differs only in
    // the digit a 16-bit mask would throw away.
    expect(switchGroupKey('Neighbour Title [0100AAA0BBBC6000][v0].nsp'),
        isNot(switchGroupKey(_base)));
  });

  test('a DLC whose index ends like a base or update id is still DLC', () {
    expect(switchPart('Sample Game Pack [0100AAA0BBBC5000][v0].nsp'),
        SwitchPart.dlc);
    expect(switchPart('Sample Game Pack [0100AAA0BBBC5800][v0].nsp'),
        SwitchPart.dlc);
  });

  test('an id with a dumper wildcard digit still joins its title', () {
    const unlocker = 'Sample Game [All DLC Unlocker] [0100AAA0BBBC500x][v1].nsp';
    expect(switchPart(unlocker), SwitchPart.dlc);
    expect(switchGroupKey(unlocker), switchGroupKey(_base));
  });

  group('switchGroupKeys, files with no title id', () {
    test('an update joins the base with the same cleaned name', () {
      final keys = switchGroupKeys(
          ['Marker Only Game.nsp', 'Marker Only Game [Update].nsp']);
      expect(keys['Marker Only Game [Update].nsp'],
          keys['Marker Only Game.nsp']);
    });

    test('an update joins the one base whose name it starts', () {
      final keys = switchGroupKeys([
        'Marker Only Game + Extra Pass.xci',
        'Marker Only Game [Update][v458752].nsp',
        'Other Game [0100DDD0EEEF2000][v0].nsp',
      ]);
      expect(keys['Marker Only Game [Update][v458752].nsp'],
          keys['Marker Only Game + Extra Pass.xci']);
    });

    test('an update that could belong to two bases joins neither', () {
      final keys = switchGroupKeys([
        'Marker Only Game Red.nsp',
        'Marker Only Game Blue.nsp',
        'Marker Only Game [Update].nsp',
      ]);
      expect(keys.values.toSet().length, 3);
    });

    test('a longer name is not a prefix match without a word break', () {
      final keys = switchGroupKeys(
          ['Marker Only Gamebook.nsp', 'Marker Only Game [Update].nsp']);
      expect(keys.values.toSet().length, 2);
    });

    test('non-Switch files get no key', () {
      expect(switchGroupKeys(['Some Old Game (USA).sfc']), isEmpty);
    });
  });

  test('non-Switch files are never grouped or parted', () {
    expect(switchGroupKey('Some Old Game (USA, Europe).md'), isNull);
    expect(switchTitleId('Another Old Game (USA) [0100AAA0BBBC4000].sfc'),
        isNull);
  });

  test('files with no title id fall back to dumper markers', () {
    expect(switchPart('Marker Only Game.nsp'), SwitchPart.base);
    expect(switchPart('Marker Only Game [Update].nsp'), SwitchPart.update);
    expect(
        switchPart('Marker Only Game [Wave 1-6 DLC Unlocker]'
            '[v1114112].nsp'),
        SwitchPart.dlc);
    expect(switchGroupKey('Marker Only Game.nsp'), isNull);
  });

  test('parts sort base first, then updates oldest to newest, then DLC', () {
    const older = 'Sample Game [0100AAA0BBBC4800][v196608].nsp';
    const newer = 'Sample Game [0100AAA0BBBC4800][v589824].nsp';
    final files = [_dlc, newer, older, _base]..sort(compareSwitchParts);
    expect(files, [_base, older, newer, _dlc]);
  });

  test('display title drops the bracketed ids, versions and tags', () {
    expect(switchDisplayTitle(_base), 'Sample Game');
    // Dumpers substitute characters the filesystem rejects; they stay in the
    // title, only the bracketed blocks go.
    expect(
        switchDisplayTitle(
            'Example Title™ 4꞉ Sequel [0100DDD0EEEF2000][v0][Base][XCI].xci'),
        'Example Title™ 4꞉ Sequel');
  });

  test('a title is named by its base, or by what most DLC share', () {
    expect(switchTitleName([_dlc, _update, _base]), 'Sample Game');
    // DLC only: the two bracketed packs clean down to the game's name.
    expect(
        switchTitleName([
          'Costume A[0100AAA0BBBC5001][v0].nsp',
          'Sample Game [Pack One] [0100AAA0BBBC5002][v0].nsp',
          'Sample Game [Pack Two] [0100AAA0BBBC5003][v0].nsp',
        ]),
        'Sample Game');
  });

  test('part labels name updates by version and number repeated DLC', () {
    expect(switchPartLabels([_base, _update, _dlc]),
        ['Base', 'Update 1.12.0', 'DLC']);
    expect(
        switchPartLabels([
          _base,
          'Sample Game [0100AAA0BBBC4800][v262144].nsp',
          _dlc,
          'Sample Game Extra Skin [0100AAA0BBBC5002][v0].nsp',
        ]),
        ['Base', 'Update v4', 'DLC 1', 'DLC 2']);
  });
}
