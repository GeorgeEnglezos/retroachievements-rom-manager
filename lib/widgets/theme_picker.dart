import 'package:material_ui/material_ui.dart';
import '../services/app_theme.dart';
import '../strings.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_focusable.dart';

/// A grid of swatch cards, one per [AppTheme]; tapping one saves it and the
/// app repaints. Five across on a wide card, fewer as it narrows, never under
/// two; a phone packs at least three smaller ones. Used by both Settings and the setup wizard.
class ThemePicker extends StatelessWidget {
  const ThemePicker({super.key});

  @override
  Widget build(BuildContext context) {
    final compact = !context.hasSideMenuLayout;
    final gap = compact ? 8.0 : 12.0;
    final minCard = compact ? 130.0 : 200.0;
    return ValueListenableBuilder<AppTheme>(
      valueListenable: appThemeListenable,
      builder: (context, current, _) => LayoutBuilder(
        builder: (context, c) {
          final columns = ((c.maxWidth + gap) ~/ (minCard + gap)).clamp(
            compact ? 3 : 2,
            compact ? 6 : 5,
          );
          // Floored, so rounding never pushes the last card to a new row.
          final width = ((c.maxWidth - gap * (columns - 1)) / columns)
              .floorToDouble();
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final theme in AppTheme.values)
                SizedBox(
                  width: width,
                  child: ThemeSwatch(
                    key: ValueKey(theme),
                    theme: theme,
                    selected: theme == current,
                    compact: compact,
                    onTap: () => appThemeListenable.save(theme),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// One palette card: the theme's ground with its menu colour as a band at the
/// left and four of its colours as dots, over the name. The selected card gets
/// a bold outline and a check in the live theme's ink.
class ThemeSwatch extends StatelessWidget {
  final AppTheme theme;
  final bool selected;
  final VoidCallback onTap;

  /// The phone form: smaller, the name on up to two lines.
  final bool compact;

  const ThemeSwatch({
    super.key,
    required this.theme,
    required this.selected,
    required this.onTap,
    this.compact = false,
  });

  /// The console palettes show their stripe; the redesign palettes, which set
  /// their own progress colour, show progress, button, danger and accent; the
  /// older palettes (progress falls back to accent) show their accent set.
  static List<Color> dotsFor(UiTokens t) => t.stripe.isNotEmpty
      ? t.stripe
      : t.progress != t.accent
          ? [t.progress, t.primary, t.danger, t.accent]
          : [t.accent, t.supported, t.accentAlt, t.accentGames];

  @override
  Widget build(BuildContext context) {
    final ui = context.ui; // live theme: label strip and selection
    final t = theme.tokens; // this card's palette: the preview
    // A console palette's menu is its ground; its selected item is the colour
    // that names it.
    final band = t.stripe.isNotEmpty ? t.navSelectedBg : t.menuBg;
    return Semantics(
      button: true,
      selected: selected,
      child: UiFocusable(
        onPressed: onTap,
        borderRadius: ui.roundLg,
        flourish: FocusFlourish.none,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: ui.surface,
              borderRadius: ui.roundLg,
            ),
            // Over the child, so the selected card's thicker outline does not
            // make it taller than its neighbours.
            foregroundDecoration: BoxDecoration(
              borderRadius: ui.roundLg,
              border: Border.all(
                color: selected ? ui.text : ui.border,
                width: selected ? 2 : ui.borderWidth,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: compact ? 40 : 46,
                  color: t.background,
                  child: Row(
                    children: [
                      Container(width: compact ? 8 : 18, color: band),
                      SizedBox(width: compact ? 6 : 4),
                      for (final c in dotsFor(t))
                        Container(
                          width: compact ? 9 : 12,
                          height: compact ? 9 : 12,
                          margin: EdgeInsets.only(left: compact ? 5 : 6),
                          decoration:
                              BoxDecoration(color: c, shape: BoxShape.circle),
                        ),
                    ],
                  ),
                ),
                Container(
                  height: compact ? 36 : 32,
                  padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 9),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: ui.hairline)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          compact
                              ? ThemeStrings.breakable(theme.label)
                              : theme.label,
                          maxLines: compact ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.body.copyWith(
                            fontSize: compact ? 12 : 13,
                            letterSpacing: compact ? 0 : null,
                            height: compact ? 14 / 12 : null,
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                      if (selected && !compact)
                        Icon(Icons.check, size: 14, color: ui.text),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
