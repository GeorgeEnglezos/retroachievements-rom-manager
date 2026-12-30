import 'package:material_ui/material_ui.dart';
import '../services/console_image.dart';
import '../theme/ui_tokens.dart';
import 'ui/console_card.dart' show lightCardInk;

// The console logos are full-color on transparency and don't tint to the theme,
// so the plate renders them through the light palette (dark ink, see
// [lightCardInk]).

/// [ConsoleLogo] on a 48px tall plate: a grey well in a light palette, white
/// under a dark one (most logos are dark ink). [width] and [height] resize it
/// (the Library cards' big chip).
class ConsoleLogoPlate extends StatelessWidget {
  final int? consoleId;
  final double width;
  final double height;

  /// Draws the hairline around the plate (the cull and storage rows).
  final bool outlined;

  const ConsoleLogoPlate({
    super.key,
    required this.consoleId,
    this.width = 48,
    this.height = 48,
    this.outlined = false,
  });

  @override
  Widget build(BuildContext context) {
    final ui = context.ui;
    return SizedBox(
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(
          // The boards draw the plain plate as a grey well on the white card;
          // a dark palette keeps the white plate the dark-ink logos need.
          color: outlined || ui.brightness == Brightness.dark
              ? ui.cardSurface
              : ui.surfaceAlt,
          borderRadius: outlined ? ui.roundMd : ui.roundSm,
          border: outlined
              ? Border.all(color: ui.hairline, width: ui.borderWidth)
              : null,
        ),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: lightCardInk(child: ConsoleLogo(consoleId: consoleId)),
        ),
      ),
    );
  }
}

/// The console's logo, or a generic one when the folder wasn't identified.
class ConsoleLogo extends StatelessWidget {
  final int? consoleId;

  const ConsoleLogo({super.key, required this.consoleId});

  @override
  Widget build(BuildContext context) {
    final tint = ConsoleImage.tintedLogos.contains(consoleId);
    return Image.asset(
      ConsoleImage.assetOrGeneric(consoleId),
      fit: BoxFit.contain,
      color: tint ? context.ui.text : null,
      colorBlendMode: tint ? BlendMode.srcIn : null,
      errorBuilder: (context, error, stack) => Center(
        child: Icon(Icons.folder,
            size: 48, color: Theme.of(context).colorScheme.primary),
      ),
    );
  }
}
