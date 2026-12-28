import 'package:flutter/material.dart';
import '../services/app_theme.dart';
import '../theme/ui_tokens.dart';
import 'ui/ui_focusable.dart';

/// A grid of swatch cards, one per [AppTheme]; tapping one saves it and the
/// app repaints. Five across on a wide card, fewer as it narrows, never under
/// two. Used by both Settings and the setup wizard.
class ThemePicker extends StatelessWidget {
  const ThemePicker({super.key});

  static const _gap = 12.0;
  static const _minCard = 200.0;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<AppTheme>(
      valueListenable: appThemeListenable,
      builder: (context, current, _) => LayoutBuilder(
        builder: (context, c) {
          final columns = ((c.maxWidth + _gap) ~/ (_minCard + _gap)).clamp(2, 5);
          final width = (c.maxWidth - _gap * (columns - 1)) / columns;
          return Wrap(
            spacing: _gap,
            runSpacing: _gap,
            children: [
              for (final theme in AppTheme.values)
                SizedBox(
                  width: width,
                  child: ThemeSwatch(
                    key: ValueKey(theme),
                    theme: theme,
                    selected: theme == current,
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

  const ThemeSwatch({
    super.key,
    required this.theme,
    required this.selected,
    required this.onTap,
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
              border: Border.all(
                color: selected ? ui.text : ui.border,
                width: selected ? 2 : ui.borderWidth,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  height: 46,
                  color: t.background,
                  child: Row(
                    children: [
                      Container(width: 18, color: band),
                      const SizedBox(width: 4),
                      for (final c in dotsFor(t))
                        Container(
                          width: 12,
                          height: 12,
                          margin: const EdgeInsets.only(left: 6),
                          decoration:
                              BoxDecoration(color: c, shape: BoxShape.circle),
                        ),
                    ],
                  ),
                ),
                Container(
                  height: 32,
                  padding: const EdgeInsets.symmetric(horizontal: 9),
                  decoration: BoxDecoration(
                    border: Border(top: BorderSide(color: ui.hairline)),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          theme.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: ui.body.copyWith(
                            fontSize: 13,
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
                      if (selected) Icon(Icons.check, size: 14, color: ui.text),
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
