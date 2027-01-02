import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../../theme/ui_tokens.dart';

/// The first of [pictures] that loads, as a cover. An upright one fills the
/// space. Any other is shown whole in the middle, because filling would cut
/// most of it away.
class CoverArt extends StatefulWidget {
  final List<ImageProvider> pictures;

  /// Shows it whole in the middle, whatever its shape.
  final bool whole;

  /// Fills the space whatever its shape, for covers lying over each other.
  final bool fill;

  /// Shown when none loads.
  final Widget fallback;

  const CoverArt({
    super.key,
    required this.pictures,
    this.whole = false,
    this.fill = false,
    required this.fallback,
  });

  @override
  State<CoverArt> createState() => _CoverArtState();
}

class _CoverArtState extends State<CoverArt> {
  // The picture being loaded, or past the end when all were tried.
  int _at = 0;
  ImageStream? _stream;
  late final _listener = ImageStreamListener(_loaded, onError: (_, _) => _next());

  // The one to show.
  ImageInfo? _best;
  bool _done = false;

  static double _shape(ImageInfo i) => i.image.width / i.image.height;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stream == null && !_done) _resolve();
  }

  @override
  void didUpdateWidget(CoverArt old) {
    super.didUpdateWidget(old);
    if (listEquals(old.pictures, widget.pictures)) return;
    _stream?.removeListener(_listener);
    _stream = null;
    _best?.dispose();
    _best = null;
    _at = 0;
    _done = false;
    _resolve();
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _best?.dispose();
    super.dispose();
  }

  void _resolve() {
    if (_at >= widget.pictures.length) {
      _done = true;
      return;
    }
    _stream = widget.pictures[_at]
        .resolve(createLocalImageConfiguration(context))
      ..addListener(_listener);
  }

  void _loaded(ImageInfo info, bool _) {
    _best?.dispose();
    setState(() {
      _best = info;
      _done = true;
    });
  }

  void _next() {
    if (!mounted) return;
    _stream?.removeListener(_listener);
    _stream = null;
    setState(() {
      _at++;
      _resolve();
    });
  }

  @override
  Widget build(BuildContext context) {
    final best = _best;
    if (!_done) return const SizedBox.expand();
    if (best == null) return widget.fallback;
    if (widget.whole) {
      return SizedBox.expand(
          child: RawImage(image: best.image, fit: BoxFit.contain));
    }
    if (widget.fill || _shape(best) < 0.9) {
      return SizedBox.expand(
          child: RawImage(image: best.image, fit: BoxFit.cover));
    }
    return Center(
      child: AspectRatio(
        aspectRatio: _shape(best),
        child: ClipRRect(
          borderRadius: context.ui.roundMd,
          child: RawImage(image: best.image, fit: BoxFit.cover),
        ),
      ),
    );
  }
}
