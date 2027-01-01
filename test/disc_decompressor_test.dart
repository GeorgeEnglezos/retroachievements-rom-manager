@TestOn('windows')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/services/disc_decompressor.dart';

void main() {
  group('DiscDecompressor.toolPathsNextTo', () {
    test('derives DolphinTool path from a Dolphin.exe path', () {
      expect(
        DiscDecompressor.toolPathsNextTo(r'C:\Emu\Dolphin\Dolphin.exe'),
        [r'C:\Emu\Dolphin\DolphinTool.exe'],
      );
    });
  });
}
