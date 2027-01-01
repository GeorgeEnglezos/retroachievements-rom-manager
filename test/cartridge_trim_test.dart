import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:rarm/services/cartridge_trim.dart';

import 'support/n3ds_image.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('trim'));
  tearDown(() => dir.deleteSync(recursive: true));

  File put(List<int> bytes, [String name = 'a.cci']) =>
      File(p.join(dir.path, name))..writeAsBytesSync(bytes);

  for (final shift in [0, 2]) {
    test('cuts after the game and puts it back, block size 2^$shift', () async {
      final whole = n3dsImage(shift: shift);
      final f = put(whole);
      expect(await trimCartridge(f.path), whole.length ~/ 2);
      expect(f.readAsBytesSync(), whole.sublist(0, whole.length ~/ 2));
      expect(trimmedSpace(f.path), whole.length ~/ 2);
      await untrimCartridge(f.path);
      expect(f.readAsBytesSync(), whole);
      expect(trimmedSpace(f.path), 0);
    });
  }

  test('never cuts a cartridge that saves in that space', () async {
    final whole = n3dsImage(savesThere: true);
    final f = put(whole);
    expect(await trimCartridge(f.path), 0);
    expect(f.readAsBytesSync(), whole);
  });

  test('never cuts data, however late it comes', () async {
    final filler = List.filled(0x800, 0xFF)..[0x7F0] = 1;
    final f = put(n3dsImage(filler: filler));
    expect(await trimCartridge(f.path), 0);
    expect(f.lengthSync(), 0x1000);
  });

  test('leaves trimmed, cut short and other files alone', () async {
    final whole = n3dsImage();
    for (final (bytes, name) in [
      (whole.sublist(0, 0x800), 'trimmed.3ds'),
      (whole.sublist(0, 0x600), 'short.3ds'),
      (List.filled(0x1000, 0xFF), 'other.cci'),
      (whole, 'package.cia'),
    ]) {
      final f = put(bytes, name);
      expect(await trimCartridge(f.path), 0, reason: name);
      expect(f.readAsBytesSync(), bytes, reason: name);
    }
    // A file with a piece missing must not be padded to look whole.
    expect(trimmedSpace(p.join(dir.path, 'short.3ds')), 0);
  });

  test('corrects a wrong mark by changing one byte', () async {
    final before = n3dsImage(flagged: false);
    final f = put(before);
    expect(await fixN3dsMark(f.path), isTrue);
    final after = f.readAsBytesSync();
    expect(after, n3dsImage());
    expect(await fixN3dsMark(f.path), isFalse, reason: 'already right');
  });

  test('leaves a really encrypted game alone', () async {
    final bytes = n3dsImage(flagged: false, readable: false);
    final f = put(bytes);
    expect(await fixN3dsMark(f.path), isFalse);
    expect(f.readAsBytesSync(), bytes);
  });

  test('ignores a header with impossible sizes', () {
    final huge = n3dsImage()..fillRange(0x104, 0x108, 0xFF);
    expect(trimmedSpace(put(huge).path), 0);
    expect(cartridgeSpace(put(n3dsImage()..[0x18E] = 40).path), isNull);
  });
}
