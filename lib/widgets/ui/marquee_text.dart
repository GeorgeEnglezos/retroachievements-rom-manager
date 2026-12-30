import 'package:material_ui/material_ui.dart';
import '../../theme/ui_tokens.dart';
import 'ui_focusable.dart';

/// One line of text that rolls right to left (the title, a gap, the title
/// again) when it is too long for its width, so a clipped title can be read.
///
/// With a mouse or gamepad it rolls for as long as the enclosing [UiFocusable]
/// or [UiFocusZoom] is hovered or focused. A touch screen has neither, so there
/// it keeps rolling by itself, resting at the start of every lap.
class MarqueeText extends StatefulWidget {
  final String text;
  final TextStyle? style;

  /// How many laps a touch screen rolls; null is without end. Only the tests
  /// set it: pumpAndSettle never returns while something moves.
  @visibleForTesting
  static int? touchLaps;

  const MarqueeText(this.text, {super.key, this.style});

  @override
  State<MarqueeText> createState() => _MarqueeTextState();
}

class _MarqueeTextState extends State<MarqueeText>
    with SingleTickerProviderStateMixin {
  static const _pixelsPerSecond = 40.0;
  static const _gap = 32.0;
  static const _touchRest = Duration(milliseconds: 1500);

  late final _ctrl = AnimationController(vsync: this);

  // What the running roll was started for; a change starts it over.
  (double, bool)? _run;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _start(double lap, bool lit) {
    if (_run == (lap, lit)) return;
    _run = (lap, lit);
    final roll = Duration(milliseconds: (lap / _pixelsPerSecond * 1000).round());
    _ctrl
      ..duration = lit ? roll : roll + _touchRest
      ..value = 0
      ..repeat(count: lit ? null : MarqueeText.touchLaps);
  }

  @override
  Widget build(BuildContext context) {
    final plain = Text(
      widget.text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: widget.style,
    );
    final lit = UiFocusable.litOf(context);
    if (!lit &&
        (!isTouchPlatform(context) || MediaQuery.disableAnimationsOf(context))) {
      _run = null;
      _ctrl.stop();
      return plain;
    }
    return LayoutBuilder(
      builder: (context, c) {
        final tp = TextPainter(
          text: TextSpan(
            text: widget.text,
            style: DefaultTextStyle.of(context).style.merge(widget.style),
          ),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final width = tp.width;
        tp.dispose();
        if (width <= c.maxWidth) {
          _run = null;
          _ctrl.stop();
          return plain;
        }

        // One lap: the text plus the gap, after which the trailing copy sits
        // exactly where the first started, so the loop has no visible seam.
        final lap = width + _gap;
        _start(lap, lit);
        final text = Text(
          widget.text,
          maxLines: 1,
          softWrap: false,
          style: widget.style,
        );
        final rest = lit
            ? 0.0
            : _touchRest.inMilliseconds / _ctrl.duration!.inMilliseconds;
        return AnimatedBuilder(
          animation: _ctrl,
          builder: (_, child) {
            final v = _ctrl.value;
            // Resting between laps, or done.
            if (!lit && (v <= rest || v == 1)) return plain;
            return UnconstrainedBox(
              alignment: AlignmentDirectional.centerStart,
              constrainedAxis: Axis.vertical,
              clipBehavior: Clip.hardEdge,
              child: Transform.translate(
                offset: Offset(-lap * (v - rest) / (1 - rest), 0),
                child: child,
              ),
            );
          },
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              text,
              const SizedBox(width: _gap),
              ExcludeSemantics(child: text),
            ],
          ),
        );
      },
    );
  }
}
