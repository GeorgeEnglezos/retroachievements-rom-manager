import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rarm/widgets/home/cover_art.dart';

/// A ready image, or one that can't be loaded.
class _Ready extends ImageProvider<_Ready> {
  final ui.Image? image;
  const _Ready(this.image);

  @override
  Future<_Ready> obtainKey(ImageConfiguration _) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_Ready key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(image == null
          ? Future.error('missing')
          : SynchronousFuture(ImageInfo(image: image!.clone())));
}

void main() {
  late ui.Image wide, tall;
  setUp(() async {
    wide = await createTestImage(width: 40, height: 30);
    tall = await createTestImage(width: 30, height: 42);
  });

  Future<List<RawImage>> shown(WidgetTester tester, List<ui.Image?> pictures) async {
    await tester.pumpWidget(MaterialApp(
      home: CoverArt(
        pictures: [for (final i in pictures) _Ready(i)],
        fallback: const Text('none'),
      ),
    ));
    await tester.pumpAndSettle();
    return tester.widgetList<RawImage>(find.byType(RawImage)).toList();
  }

  testWidgets('an upright picture fills the space', (tester) async {
    final images = await shown(tester, [null, tall]);
    expect(images.single.image!.height, 42);
    expect(images.single.fit, BoxFit.cover);
  });

  testWidgets('a wide one alone is shown whole', (tester) async {
    final images = await shown(tester, [null, wide]);
    // At its own shape, in the middle, drawn once.
    final shape = tester.getSize(find.byType(RawImage));
    expect(shape.aspectRatio, closeTo(4 / 3, 0.01));
    expect(tester.getCenter(find.byType(RawImage)),
        tester.getCenter(find.byType(CoverArt)));
    expect(images, hasLength(1));
  });

  // A two-screen screenshot is upright too, so the shape says nothing.
  testWidgets('the first one wins whatever its shape', (tester) async {
    final images = await shown(tester, [wide, tall]);
    expect(images.single.image!.width, 40);
  });

  testWidgets('nothing that loads gives the fallback', (tester) async {
    await shown(tester, [null]);
    expect(find.text('none'), findsOneWidget);
  });
}
