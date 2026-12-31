import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:rarm/services/icon_service.dart';

void main() {
  group('IconService.squareIcon', () {
    test('converts a PNG to valid ICO bytes', () {
      final png = img.encodePng(img.Image(width: 8, height: 8));
      final ico = IconService.squareIcon(png, ico: true);
      expect(ico, isNotNull);
      // ICO magic: reserved(0) + type(1, icon). First 4 bytes = 00 00 01 00.
      expect(ico!.sublist(0, 4), [0, 0, 1, 0]);
    });

    test('a wide picture keeps its shape, with clear bars', () {
      final wide = img.Image(width: 80, height: 20)
        ..clear(img.ColorRgb8(255, 0, 0));
      final icon = img.decodePng(Uint8List.fromList(
          IconService.squareIcon(img.encodePng(wide), ico: false)!))!;
      expect((icon.width, icon.height), (256, 256));
      expect(icon.getPixel(128, 128).a, 255);
      expect(icon.getPixel(128, 20).a, 0);
    });

    test('returns null for non-image bytes', () {
      expect(IconService.squareIcon([1, 2, 3, 4], ico: true), isNull);
    });
  });
}
