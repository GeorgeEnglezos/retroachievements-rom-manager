import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rarm/widgets/ui/ui_progress_bar.dart';

void main() {
  Widget host(Widget child) => MaterialApp(
    home: Scaffold(body: SizedBox(width: 200, child: child)),
  );

  testWidgets('prints the count beside the bar', (tester) async {
    await tester.pumpWidget(
      host(const UiProgressBar(value: 8 / 37, count: '8/37')),
    );
    expect(find.text('8/37'), findsOneWidget);
    final bar = tester.getRect(find.byType(CustomPaint).last);
    expect(tester.getRect(find.text('8/37')).left, greaterThan(bar.right));
  });

  testWidgets('without a count the bar takes the whole width', (tester) async {
    await tester.pumpWidget(host(const UiProgressBar(value: 0.5)));
    expect(find.byType(Text), findsNothing);
    expect(tester.getSize(find.byType(UiProgressBar)).width, 200);
  });

  // Paints [bar] on a 200px strip and returns the colour at each x.
  Future<Color> Function(double) probe(WidgetTester tester) => (x) async {
    final image = await tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const Key('bar')),
      );
      return boundary.toImage();
    });
    final data = (await tester.runAsync(
      () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
    ))!;
    final o = (x.toInt()) * 4;
    return Color.fromARGB(
      data.getUint8(o + 3),
      data.getUint8(o),
      data.getUint8(o + 1),
      data.getUint8(o + 2),
    );
  };

  testWidgets('count draws one block per item: 5 of 20 fills 5 blocks', (
    tester,
  ) async {
    const fill = Color(0xFF0000FF);
    const trough = Color(0xFFCCCCCC);
    await tester.pumpWidget(
      host(
        const RepaintBoundary(
          key: Key('bar'),
          child: UiProgressBar.count(
            earned: 5,
            total: 20,
            height: 10,
            color: fill,
            trough: trough,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final at = probe(tester);
    // 200px / 20 blocks: the middle of block i is at 10 * i + 4.
    for (var i = 0; i < 20; i++) {
      expect(await at(10.0 * i + 4), i < 5 ? fill : trough, reason: 'block $i');
    }
  });

  testWidgets('shared blocks still show one earned and one missing', (
    tester,
  ) async {
    const fill = Color(0xFF0000FF);
    const trough = Color(0xFFCCCCCC);
    Future<void> show(int earned) async {
      await tester.pumpWidget(
        host(
          RepaintBoundary(
            key: const Key('bar'),
            child: UiProgressBar.count(
              earned: earned,
              total: 182,
              color: fill,
              trough: trough,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    // 182 achievements on 200px share 50 blocks, 4px apart.
    await show(1);
    expect(await probe(tester)(1), fill);
    await show(181);
    expect(await probe(tester)(197), trough);
  });
}
