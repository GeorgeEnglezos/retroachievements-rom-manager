import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/services/disc_tools.dart';
import 'package:rarm/services/space_worker.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('tells chdman, an old one and something else apart', () {
    expect(chdmanCheck('chdman createcd: x\nchdman createdvd: y'),
        ChdmanCheck.ok);
    expect(chdmanCheck('chdman createcd: x'), ChdmanCheck.tooOld);
    expect(chdmanCheck('Usage: something'), ChdmanCheck.notChdman);
  });

  test('a program with another name is never run', () async {
    SharedPreferences.setMockInitialValues({});
    expect(await chooseChdman(p.join('nowhere', 'setup.exe')),
        ChdmanCheck.notChdman);
  });

  test('reads the last progress in a piece of output', () {
    expect(chdmanProgress('Compressing, 1.0% complete... (ratio=40.0%)\r'
        'Compressing, 42.5% complete... (ratio=38.1%)\r'), 0.425);
    expect(chdmanProgress('Compression complete ... final ratio = 50%'), isNull);
  });

  test('DVD only for the .iso files of PS2 and PSP', () {
    expect(chdmanArgs('a.iso', 'a.chd', 21).first, 'createdvd');
    expect(chdmanArgs('a.cue', 'a.chd', 21).first, 'createcd');
    expect(chdmanArgs('a.iso', 'a.chd', 12).first, 'createcd');
    expect(chdmanArgs('a.iso', 'a.chd', 41),
        ['createdvd', '-hs', '2048', '-i', 'a.iso', '-o', 'a.chd']);
  });
}
