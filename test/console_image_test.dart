import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/services/console_image.dart';
import 'package:rarm/services/console_map.dart';

void main() {
  group('ConsoleImage.assetFor', () {
    test('every console has a logo file in the app', () {
      final ids = [
        ...ConsoleMap.consoleNames.keys,
        ...ConsoleMap.displayNames.keys,
      ];
      expect([
        for (final id in ids)
          if (!File(ConsoleImage.assetFor(id)!).existsSync()) id,
      ], isEmpty);
    });
    test('null id returns null', () {
      expect(ConsoleImage.assetFor(null), isNull);
    });
  });
}
