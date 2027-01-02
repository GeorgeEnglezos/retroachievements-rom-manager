import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// A dashed outline: an empty place to fill.
class DashedOutline extends CustomPainter {
  final Color color;
  final BorderRadius radius;
  final double width;
  const DashedOutline(this.color, this.radius, {this.width = 1});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = color;
    final outline = Path()
      ..addRRect(radius.toRRect((Offset.zero & size).deflate(width / 2)));
    for (final ui.PathMetric line in outline.computeMetrics()) {
      for (var at = 0.0; at < line.length; at += 7) {
        canvas.drawPath(line.extractPath(at, at + 4), paint);
      }
    }
  }

  @override
  bool shouldRepaint(DashedOutline old) =>
      old.color != color || old.radius != radius || old.width != width;
}
