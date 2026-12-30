import 'package:material_ui/material_ui.dart';
import '../../theme/ui_tokens.dart';

/// Segmented progress bar: [segments] square blocks with 2px gaps, filled
/// left to right in [color] (default the palette's progress fill) over
/// [trough]. The fill is continuous, so a block can be part filled. [value] is
/// 0..1. Pass [count] (like "8/37") to print it bold beside the bar, as every
/// achievement bar in the design does. [UiProgressBar.count] draws one block
/// per item, so 5 of 20 shows 5 filled blocks of 20; a bar too narrow for that
/// many blocks shares them (see [_BlocksPainter.minStep]). Override [color] and [trough] when the
/// bar sits on artwork or a scrim, where palette inks would be the wrong
/// contrast.
class UiProgressBar extends StatelessWidget {
  final double value;
  final double height;
  final Color? color;
  final Color? trough;
  final String? count;
  final int segments;

  const UiProgressBar({
    super.key,
    required this.value,
    this.height = 10,
    this.color,
    this.trough,
    this.count,
    this.segments = 10,
  });

  /// One block per item: [earned] of [total] blocks filled. With no [total]
  /// it draws the default ten empty blocks.
  const UiProgressBar.count({
    super.key,
    required int earned,
    required int total,
    this.height = 10,
    this.color,
    this.trough,
    this.count,
  }) : value = total <= 0 ? 0.0 : earned / total,
       segments = total < 1 ? 10 : total;

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    final bar = SizedBox(
      height: height,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: value.clamp(0.0, 1.0)),
        duration: UiMotion.slow,
        curve: UiMotion.curve,
        builder: (context, t, _) => CustomPaint(
          size: Size.infinite,
          painter: _BlocksPainter(
            value: t.clamp(0.0, 1.0),
            segments: segments,
            fill: color ?? ui.progress,
            trough: trough ?? ui.trough,
          ),
        ),
      ),
    );
    if (count == null) return bar;
    return Row(
      children: [
        Expanded(child: bar),
        const SizedBox(width: 6),
        Text(
          count!,
          style: ui.mono.copyWith(fontSize: 12, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}

class _BlocksPainter extends CustomPainter {
  final double value;
  final int segments;
  final Color fill;
  final Color trough;

  const _BlocksPainter({
    required this.value,
    required this.segments,
    required this.fill,
    required this.trough,
  });

  static const _gap = 2.0;

  /// Narrowest block-plus-gap step: more segments than fit share blocks.
  static const minStep = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    final fit = (size.width / minStep).floor();
    final n = segments.clamp(1, fit < 1 ? 1 : fit);
    final step = size.width / n;
    var cut = size.width * value;
    // Shared blocks: any progress must show, and unfinished must not look full.
    if (n < segments && n > 1 && value > 0 && value < 1) {
      cut = cut.clamp(step - _gap, (n - 1) * step);
    }
    final fillPaint = Paint()..color = fill;
    final troughPaint = Paint()..color = trough;
    for (var i = 0; i < n; i++) {
      final block = Rect.fromLTWH(i * step, 0, step - _gap, size.height);
      canvas.drawRect(block, troughPaint);
      if (cut > block.left) {
        canvas.drawRect(
          Rect.fromLTRB(
              block.left, 0, cut.clamp(block.left, block.right), size.height),
          fillPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_BlocksPainter old) =>
      old.value != value ||
      old.segments != segments ||
      old.fill != fill ||
      old.trough != trough;
}
