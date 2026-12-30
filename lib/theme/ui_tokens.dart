import 'package:flutter/material.dart';

/// Motion: one duration per kind of change and one curve, so every effect in
/// the app moves at the same pace. Timers and debounces are not motion.
abstract final class UiMotion {
  /// Hover, press and focus feedback.
  static const fast = Duration(milliseconds: 140);

  /// Scrolls, page changes, flips and short one-shot flourishes.
  static const medium = Duration(milliseconds: 250);

  /// Longer one-shots: progress fills, the tile tilt, the mastery pulse.
  static const slow = Duration(milliseconds: 450);

  static const Curve curve = Curves.easeOutCubic;
}

/// The focus/hover zoom of a square game or console tile.
const double uiTilePop = 1.12;

/// App-wide layout breakpoints (logical px). One source of truth so the shell
/// chrome, content grids and dialogs all flip at the same widths, rather than
/// each widget picking its own number (which left a zone where a mobile nav bar
/// framed a desktop-style body).
///
/// - [kBreakCompact]: below this the UI goes single-column / phone form (list
///   instead of grid, shortcuts as chips, no progress bars).
/// - [kBreakWide]: at/above this the desktop chrome appears (left sidebar,
///   two-pane dialogs, the fitted dashboard). Between the two is the tablet
///   middle ground: grid content, but still the compact chrome.
const double kBreakCompact = 600;
const double kBreakWide = 900;

/// A fixed danger red that reads the same in every palette.
const Color kDangerColor = Color(0xFFE53935);

/// Cover-art scrim and the ink that sits on it. Box art is full-colour in
/// any palette, so text over it needs a fixed dark veil and light ink
/// rather than palette tokens that would invert with the theme. Fixed for the
/// same reason [kDangerColor] is. Used by the dashboard hero and the cover
/// tiles; reach for these instead of a new black-and-white pair.
const Color kScrim = Color(0xFF1A1622);
const Color kOnScrim = Color(0xFFF8F5EE);
const Color kOnScrimMuted = Color(0xFFCFC7D8);

/// Accent for anything highlighted on the scrim: labels, readouts, progress
/// fills. The scrim is dark in every theme, so a light palette's dark
/// [UiTokens.accent] sits near 3:1 on it; butter clears 12:1 either way.
const Color kOnScrimAccent = Color(0xFFFCDC7E);

/// The one font family every text style uses. A later switch (to DM Sans, say)
/// is this line plus the font asset.
abstract final class UiFonts {
  static const family = 'Inter';
}

/// Design tokens, attached to [ThemeData] as a [ThemeExtension] and read via
/// `Theme.of(context).extension<UiTokens>()!` or `context.ui`. One palette per
/// [AppTheme]; [standard] (Dreamcast) is the default.
///
/// Never hardcode a color or a corner radius in a widget: take it from here.
@immutable
class UiTokens extends ThemeExtension<UiTokens> {
  // Palette (role-based)
  final Color background; // app background / scaffold
  final Color surface; // card / panel surface
  final Color surfaceAlt; // raised surface: hover, selected row, active tab
  final Color text; // primary text + icons
  final Color
  accent; // primary accent: buttons, links, selection, active, error
  final Color accentAlt; // secondary accent, 3rd hue of the accent set
  final Color accentGames; // game-specific highlight (e.g. ACH badge)
  final Color border; // control outline: buttons, inputs, segmented
  final Color trough; // progress trough / inset fill
  final Color supported; // supported / has-achievements status
  final Color warning; // error status
  final Color muted; // secondary text
  final Color favoriteFill; // favorite card fill
  final Color favoriteInk; // labels/icons on a favorite card

  // Redesign roles. A palette that leaves one null gets the fallback in its
  // getter below, so the older palettes need not declare them.
  final Color? _primary;
  final Color? _onPrimary;
  final Color? _progress;
  final Color? _danger;
  final Color? _hairline;
  final Color? _menuBg;
  final Color? _menuInk;
  final Color? _menuMuted;
  final Color? _navSelectedBg;
  final Color? _navSelectedFg;

  /// Colour bands drawn across the top of the side menu, left to right. Empty
  /// for a theme without one.
  final List<Color> stripe;

  // Geometry
  final Brightness brightness;
  final double unit;
  final double radius; // control corner radius; see roundSm/roundMd/roundLg
  final Offset cardShadow;
  final Offset controlShadow;
  final double borderWidth;

  const UiTokens({
    required this.background,
    required this.surface,
    required this.surfaceAlt,
    required this.text,
    required this.accent,
    required this.accentAlt,
    required this.accentGames,
    required this.border,
    required this.trough,
    required this.supported,
    required this.warning,
    required this.muted,
    required this.favoriteFill,
    required this.favoriteInk,
    required this.brightness,
    required this.unit,
    required this.radius,
    required this.cardShadow,
    required this.controlShadow,
    required this.borderWidth,
    Color? primary,
    Color? onPrimary,
    Color? progress,
    Color? danger,
    Color? hairline,
    Color? menuBg,
    Color? menuInk,
    Color? menuMuted,
    Color? navSelectedBg,
    Color? navSelectedFg,
    this.stripe = const [],
  }) : _primary = primary,
       _onPrimary = onPrimary,
       _progress = progress,
       _danger = danger,
       _hairline = hairline,
       _menuBg = menuBg,
       _menuInk = menuInk,
       _menuMuted = menuMuted,
       _navSelectedBg = navSelectedBg,
       _navSelectedFg = navSelectedFg;

  /// Palette-only const constructor. Every theme shares the same geometry
  /// (8px unit, 6px control radius, hairline border, no shadows), so a palette
  /// declares just its colours and brightness.
  const UiTokens.palette({
    required this.background,
    required this.surface,
    required this.surfaceAlt,
    required this.text,
    required this.accent,
    required this.accentAlt,
    required this.accentGames,
    required this.border,
    required this.trough,
    required this.supported,
    required this.warning,
    required this.muted,
    required this.favoriteFill,
    required this.favoriteInk,
    required this.brightness,
    Color? primary,
    Color? onPrimary,
    Color? progress,
    Color? danger,
    Color? hairline,
    Color? menuBg,
    Color? menuInk,
    Color? menuMuted,
    Color? navSelectedBg,
    Color? navSelectedFg,
    this.stripe = const [],
  }) : _primary = primary,
       _onPrimary = onPrimary,
       _progress = progress,
       _danger = danger,
       _hairline = hairline,
       _menuBg = menuBg,
       _menuInk = menuInk,
       _menuMuted = menuMuted,
       _navSelectedBg = navSelectedBg,
       _navSelectedFg = navSelectedFg,
       unit = 8,
       radius = 6,
       cardShadow = Offset.zero,
       controlShadow = Offset.zero,
       borderWidth = 1;

  // ── Redesign palettes ─────────────────────────────────────────────────────
  // Translated from the design boards (pilot/themes.mjs). The boards' control
  // outline (#cfd2d6 and its mappings) sits near 1.5:1, under the 3:1 a
  // component boundary needs, so [border] takes the boards' next darker grey;
  // the drawn light rule lives on as [hairline]. accentAlt, accentGames and
  // supported are not drawn anywhere, so each palette picks its own hues.

  /// Indigo: a deep indigo menu, yellow buttons, indigo progress.
  static const UiTokens indigo = UiTokens.palette(
    background: Color(0xFFF3F2F8),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFE8E6F1),
    text: Color(0xFF17162B),
    accent: Color(0xFF3D37A6),
    accentAlt: Color(0xFF0B5C8A),
    accentGames: Color(0xFF7A4A00),
    border: Color(0xFF8C89A6),
    trough: Color(0xFFDCD9EA),
    supported: Color(0xFF1B6B3A),
    warning: Color(0xFFB42318),
    muted: Color(0xFF57546F),
    favoriteFill: Color(0xFF3D37A6), // placeholder = accent
    favoriteInk: Color(0xFFF3F2F8), // placeholder = background
    brightness: Brightness.light,
    primary: Color(0xFFFFC93C),
    onPrimary: Color(0xFF17162B),
    progress: Color(0xFF4A43C4),
    hairline: Color(0xFFDDDBE8),
    menuBg: Color(0xFF26226E),
    menuInk: Color(0xFFFFFFFF),
    menuMuted: Color(0xFFC9C5F0),
    navSelectedBg: Color(0xFFFFC93C),
    navSelectedFg: Color(0xFF1B1840),
  );

  /// Berry: cool grey grounds, berry buttons, progress and selected item.
  static const UiTokens berry = UiTokens.palette(
    background: Color(0xFFEBEAF0),
    surface: Color(0xFFF8F7FB),
    surfaceAlt: Color(0xFFDFDEE6),
    text: Color(0xFF1B1A24),
    accent: Color(0xFFA1235A),
    accentAlt: Color(0xFF1F4FA8),
    accentGames: Color(0xFF6A3D00),
    border: Color(0xFF8C8AA0),
    trough: Color(0xFFD3D1DB),
    supported: Color(0xFF1B6B3A),
    warning: Color(0xFFB3261E),
    muted: Color(0xFF55536A),
    favoriteFill: Color(0xFFA1235A), // placeholder = accent
    favoriteInk: Color(0xFFEBEAF0), // placeholder = background
    brightness: Brightness.light,
    primary: Color(0xFFA1235A),
    onPrimary: Color(0xFFFFFFFF),
    progress: Color(0xFFC2286E),
    hairline: Color(0xFFD6D5DE),
    menuBg: Color(0xFFDEDDE5),
    navSelectedBg: Color(0xFFA1235A),
    navSelectedFg: Color(0xFFFFFFFF),
  );

  /// Dreamcast, the default: white shell, the pad's face buttons. Blue
  /// buttons, green progress, a red selected menu item, all four on the stripe.
  static const UiTokens dreamcast = UiTokens.palette(
    background: Color(0xFFE9EBEE),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFDDE1E6),
    text: Color(0xFF14171C),
    accent: Color(0xFF0857B0),
    accentAlt: Color(0xFF6A2FB0),
    accentGames: Color(0xFF7A4C00),
    border: Color(0xFF757D87),
    trough: Color(0xFFCDD0D3),
    supported: Color(0xFF17692F),
    warning: Color(0xFFB71C1C),
    muted: Color(0xFF4E5661),
    favoriteFill: Color(0xFF0857B0), // placeholder = accent
    favoriteInk: Color(0xFFE9EBEE), // placeholder = background
    brightness: Brightness.light,
    primary: Color(0xFF0A63C9),
    onPrimary: Color(0xFFFFFFFF),
    progress: Color(0xFF1B8A3C),
    navSelectedBg: Color(0xFFC62828),
    navSelectedFg: Color(0xFFFFFFFF),
    stripe: [
      Color(0xFFD32F2F),
      Color(0xFF0A63C9),
      Color(0xFFFFD60A),
      Color(0xFF1B8A3C),
    ],
  );

  /// SNES: grey shell, blue buttons, green progress, a yellow selected item.
  static const UiTokens snes = UiTokens.palette(
    background: Color(0xFFD9D8D5),
    surface: Color(0xFFEEEDEA),
    surfaceAlt: Color(0xFFCAC9C5),
    text: Color(0xFF1B1B1F),
    accent: Color(0xFF1D4A9C),
    accentAlt: Color(0xFF5A2A8A),
    accentGames: Color(0xFF5C4000),
    border: Color(0xFF6B6B70),
    trough: Color(0xFFBFBEBD),
    supported: Color(0xFF14582A),
    warning: Color(0xFF9E1B1B),
    muted: Color(0xFF45454B),
    favoriteFill: Color(0xFF1D4A9C), // placeholder = accent
    favoriteInk: Color(0xFFD9D8D5), // placeholder = background
    brightness: Brightness.light,
    progress: Color(0xFF147A34),
    navSelectedBg: Color(0xFFFFD60A),
    navSelectedFg: Color(0xFF1B1B1F),
    stripe: [
      Color(0xFFC8102E),
      Color(0xFFFFD60A),
      Color(0xFF1D4A9C),
      Color(0xFF147A34),
    ],
  );

  // ── App palettes ──────────────────────────────────────────────────────────

  // RetroAchievements: the site's own default dark scheme, taken from RAWeb's
  // resources/css/theme.css (--bg-color, --box-bg-color, --embed-color, gold
  // --link-color, blue --heading-color). Three of its values are pulled
  // brighter than the site's because the contrast invariants in
  // ui_tokens_test.dart reject them: the divider (#5A5A5A), the muted ink
  // (#4B4B4B) and the danger red (pure #FF0000) all land under AA on our
  // surfaces, so they use the nearest tone from RA's own Tailwind palette.
  static const UiTokens dark = UiTokens.palette(
    background: Color(0xFF1A1A1A), // --bg-color
    surface: Color(0xFF232323), // --box-bg-color
    surfaceAlt: Color(0xFF2A2A2A), // --embed-highlight-color
    text: Color(0xFFC8C8C8), // --text-color
    accent: Color(0xFFCC9900), // --link-color, the RA gold
    accentAlt: Color(0xFF2C97FA), // --heading-color, the RA blue
    accentGames: Color(0xFFA78BFA), // violet-400: 5th hue, RA has no own one
    border: Color(0xFF737373), // neutral-500; RA's #5A5A5A divider is 2.3:1
    trough: Color(0xFF383838),
    supported: Color(0xFF22C55E), // green-500
    warning: Color(0xFFF87171), // red-400; RA's #FF0000 is 3.6:1
    muted: Color(0xFFA3A3A3), // neutral-400; RA's #4B4B4B is 1.4:1
    favoriteFill: Color(0xFFCC9900), // placeholder = accent
    favoriteInk: Color(0xFF1A1A1A), // placeholder = background
    brightness: Brightness.dark,
  );

  // Each clears the same WCAG bar: every ink at 4.5:1 on all three grounds,
  // the border at 3:1 on surface, five distinct accents. See
  // ui_tokens_test.dart, which runs those invariants over every AppTheme.
  /// True black, bright accents: max contrast, OLED-friendly.
  static const UiTokens oled = UiTokens.palette(
    background: Color(0xFF000000),
    surface: Color(0xFF0B0B0B),
    surfaceAlt: Color(0xFF1C1C1C),
    text: Color(0xFFFFFFFF),
    accent: Color(0xFF7DD3FC),
    accentAlt: Color(0xFFC4B5FD),
    accentGames: Color(0xFFFCD34D),
    border: Color(0xFF6E6E6E),
    trough: Color(0xFF2A2A2A),
    supported: Color(0xFF6EE7B7),
    warning: Color(0xFFFCA5A5),
    muted: Color(0xFFA6A6A6),
    favoriteFill: Color(0xFF7DD3FC), // placeholder = accent
    favoriteInk: Color(0xFF000000), // placeholder = background
    brightness: Brightness.dark,
  );

  /// GitHub dark: navy-black grounds, GitHub's blue/purple/green accents.
  static const UiTokens github = UiTokens.palette(
    background: Color(0xFF0D1117),
    surface: Color(0xFF161B22),
    surfaceAlt: Color(0xFF232A34),
    text: Color(0xFFE6EDF3),
    accent: Color(0xFF6CB6FF),
    accentAlt: Color(0xFFC297FF),
    accentGames: Color(0xFFE3B341),
    border: Color(0xFF6E7681),
    trough: Color(0xFF2D333B),
    supported: Color(0xFF57D364),
    warning: Color(0xFFF08A8A),
    muted: Color(0xFFA6B0BC),
    favoriteFill: Color(0xFF6CB6FF), // placeholder = accent
    favoriteInk: Color(0xFF0D1117), // placeholder = background
    brightness: Brightness.dark,
  );

  /// Game Boy DMG: the pea-green LCD, dark-green ink and accents.
  static const UiTokens gameboy = UiTokens.palette(
    background: Color(0xFF9BBC0F),
    surface: Color(0xFFAECB2E),
    surfaceAlt: Color(0xFFC3DA5C),
    text: Color(0xFF0C300C),
    accent: Color(0xFF143C14),
    accentAlt: Color(0xFF0A3A3A),
    accentGames: Color(0xFF4A2F00),
    border: Color(0xFF3A5210),
    trough: Color(0xFF8BAC0F),
    supported: Color(0xFF1F4A00),
    warning: Color(0xFF7A1414),
    muted: Color(0xFF1C4014),
    favoriteFill: Color(0xFF143C14), // placeholder = accent
    favoriteInk: Color(0xFF9BBC0F), // placeholder = background
    brightness: Brightness.light,
  );

  /// Soft lilac light theme.
  static const UiTokens lavenderLight = UiTokens.palette(
    background: Color(0xFFEDEAF7),
    surface: Color(0xFFFAFAFF),
    surfaceAlt: Color(0xFFE6E0F4),
    text: Color(0xFF1C1836),
    accent: Color(0xFF6D28D9),
    accentAlt: Color(0xFF1D4ED8),
    accentGames: Color(0xFF7A5600),
    border: Color(0xFF7C6FA8),
    trough: Color(0xFFDED6F0),
    supported: Color(0xFF1B6B24),
    warning: Color(0xFF9E1B1B),
    muted: Color(0xFF524678),
    favoriteFill: Color(0xFF6D28D9), // placeholder = accent
    favoriteInk: Color(0xFFEDEAF7), // placeholder = background
    brightness: Brightness.light,
  );

  /// Neutral grey light theme with a muted steel-blue accent.
  static const UiTokens slate = UiTokens.palette(
    background: Color(0xFFE8E8E8),
    surface: Color(0xFFF4F4F4),
    surfaceAlt: Color(0xFFE0E0E0),
    text: Color(0xFF1A1A1A),
    accent: Color(0xFF33506F),
    accentAlt: Color(0xFF1D4ED8),
    accentGames: Color(0xFF6E5600),
    border: Color(0xFF808080),
    trough: Color(0xFFDADADA),
    supported: Color(0xFF1B6B24),
    warning: Color(0xFF9E1B1B),
    muted: Color(0xFF515151),
    favoriteFill: Color(0xFF33506F), // placeholder = accent
    favoriteInk: Color(0xFFE8E8E8), // placeholder = background
    brightness: Brightness.light,
  );

  /// Greyscale light: white grounds, ink-only accents (hue-blind safe).
  static const UiTokens monochromeLight = UiTokens.palette(
    background: Color(0xFFFFFFFF),
    surface: Color(0xFFF5F5F5),
    surfaceAlt: Color(0xFFE2E2E2),
    text: Color(0xFF000000),
    accent: Color(0xFF1A1A1A),
    accentAlt: Color(0xFF3A3A3A),
    accentGames: Color(0xFF505050),
    border: Color(0xFF757575),
    trough: Color(0xFFE2E2E2),
    supported: Color(0xFF2E2E2E),
    warning: Color(0xFF444444),
    muted: Color(0xFF505050),
    favoriteFill: Color(0xFF1A1A1A), // placeholder = accent
    favoriteInk: Color(0xFFFFFFFF), // placeholder = background
    brightness: Brightness.light,
    // Delete stays red even here: it is the one hue that must mean "careful".
    danger: Color(0xFFC62828),
  );

  /// The default palette: the `context.ui` fallback and the tests' theme.
  static const UiTokens standard = dreamcast;

  /// Corner radii, derived from [radius] (the control radius). Small: tiles,
  /// badges, thumbnails. Medium: buttons, inputs, chips. Large: cards,
  /// panels, dialogs.
  BorderRadius get roundSm => BorderRadius.circular(radius - 3);
  BorderRadius get roundMd => BorderRadius.circular(radius);
  BorderRadius get roundLg => BorderRadius.circular(radius + 2);

  /// Kept for existing call sites; the redesign has no fully rounded shapes,
  /// so it is the control radius.
  static const BorderRadius pill = BorderRadius.all(Radius.circular(6));

  /// The five-hue accent set, in order. Use it wherever a palette of distinct
  /// but equal colors is needed (folder group headers, per-item highlights).
  List<Color> get accents => [
    accent,
    supported,
    accentAlt,
    accentGames,
    warning,
  ];

  /// Fill of a primary button, a selected chip and the busy bar.
  Color get primary => _primary ?? accent;

  /// Ink on [primary].
  Color get onPrimary => _onPrimary ?? background;

  /// Earned blocks of a segmented progress bar; [trough] is the empty ones.
  Color get progress => _progress ?? accent;

  /// Fill of a delete button and ink of a delete menu entry.
  Color get danger => _danger ?? warning;

  /// Ink on [danger]. The surface clears it in every palette: light palettes
  /// pair a dark red with a light surface, dark ones the reverse.
  Color get onDanger => surface;

  /// The light 1px rule around cards, panels and dialogs and under section
  /// titles. Controls keep the darker [border].
  Color get hairline => _hairline ?? Color.lerp(surface, border, 0.55)!;

  /// Side menu ground, ink and secondary ink.
  Color get menuBg => _menuBg ?? background;
  Color get menuInk => _menuInk ?? text;
  Color get menuMuted => _menuMuted ?? muted;

  /// Selected side menu item. Without its own colour a light palette fills
  /// with [primary] and a dark one uses the raised surface.
  Color get navSelectedBg =>
      _navSelectedBg ??
      (brightness == Brightness.light ? primary : surfaceAlt);
  Color get navSelectedFg =>
      _navSelectedFg ??
      (brightness == Brightness.light ? onPrimary : text);

  /// Backdrop for console tiles and home shortcut cards. Full-color console
  /// logos need a light backdrop: a light palette's own surface, and a white
  /// plate (with dark ink, see console_card.dart) under a dark one.
  Color get cardSurface =>
      brightness == Brightness.light ? surface : const Color(0xFFFFFFFF);

  /// Hard offset shadow (no blur). Returns no shadow when the offset is zero.
  List<BoxShadow> shadow([Offset? offset]) {
    final o = offset ?? cardShadow;
    if (o == Offset.zero) return const [];
    return [BoxShadow(color: border, offset: o, blurRadius: 0)];
  }

  /// Page and section titles: bold, slightly tightened.
  TextStyle get display => TextStyle(
    fontFamily: UiFonts.family,
    fontWeight: FontWeight.w700,
    fontSize: 22,
    color: text,
    height: 1.2,
    letterSpacing: -0.2,
  );

  /// Small bold labels: field labels, group headings, button text. Mixed case,
  /// no tracking (the name is historical).
  TextStyle get labelCaps => TextStyle(
    fontFamily: UiFonts.family,
    fontWeight: FontWeight.w600,
    fontSize: 13,
    color: text,
  );

  TextStyle get body => TextStyle(
    fontFamily: UiFonts.family,
    fontWeight: FontWeight.w400,
    fontSize: 14,
    color: text,
  );

  /// Numbers and readouts: the body face with tabular figures, so counts line
  /// up in columns.
  TextStyle get mono => TextStyle(
    fontFamily: UiFonts.family,
    fontWeight: FontWeight.w600,
    fontSize: 13,
    color: text,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  @override
  UiTokens copyWith({
    Color? background,
    Color? surface,
    Color? surfaceAlt,
    Color? text,
    Color? accent,
    Color? accentAlt,
    Color? accentGames,
    Color? border,
    Color? trough,
    Color? supported,
    Color? warning,
    Color? muted,
    Color? favoriteFill,
    Color? favoriteInk,
    Brightness? brightness,
    double? unit,
    double? radius,
    Offset? cardShadow,
    Offset? controlShadow,
    double? borderWidth,
    Color? primary,
    Color? onPrimary,
    Color? progress,
    Color? danger,
    Color? hairline,
    Color? menuBg,
    Color? menuInk,
    Color? menuMuted,
    Color? navSelectedBg,
    Color? navSelectedFg,
    List<Color>? stripe,
  }) => UiTokens(
    background: background ?? this.background,
    surface: surface ?? this.surface,
    surfaceAlt: surfaceAlt ?? this.surfaceAlt,
    text: text ?? this.text,
    accent: accent ?? this.accent,
    accentAlt: accentAlt ?? this.accentAlt,
    accentGames: accentGames ?? this.accentGames,
    border: border ?? this.border,
    trough: trough ?? this.trough,
    supported: supported ?? this.supported,
    warning: warning ?? this.warning,
    muted: muted ?? this.muted,
    favoriteFill: favoriteFill ?? this.favoriteFill,
    favoriteInk: favoriteInk ?? this.favoriteInk,
    brightness: brightness ?? this.brightness,
    unit: unit ?? this.unit,
    radius: radius ?? this.radius,
    cardShadow: cardShadow ?? this.cardShadow,
    controlShadow: controlShadow ?? this.controlShadow,
    borderWidth: borderWidth ?? this.borderWidth,
    primary: primary ?? _primary,
    onPrimary: onPrimary ?? _onPrimary,
    progress: progress ?? _progress,
    danger: danger ?? _danger,
    hairline: hairline ?? _hairline,
    menuBg: menuBg ?? _menuBg,
    menuInk: menuInk ?? _menuInk,
    menuMuted: menuMuted ?? _menuMuted,
    navSelectedBg: navSelectedBg ?? _navSelectedBg,
    navSelectedFg: navSelectedFg ?? _navSelectedFg,
    stripe: stripe ?? this.stripe,
  );

  @override
  UiTokens lerp(ThemeExtension<UiTokens>? other, double t) {
    if (other is! UiTokens) return this;
    return UiTokens(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceAlt: Color.lerp(surfaceAlt, other.surfaceAlt, t)!,
      text: Color.lerp(text, other.text, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentAlt: Color.lerp(accentAlt, other.accentAlt, t)!,
      accentGames: Color.lerp(accentGames, other.accentGames, t)!,
      border: Color.lerp(border, other.border, t)!,
      trough: Color.lerp(trough, other.trough, t)!,
      supported: Color.lerp(supported, other.supported, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      muted: Color.lerp(muted, other.muted, t)!,
      favoriteFill: Color.lerp(favoriteFill, other.favoriteFill, t)!,
      favoriteInk: Color.lerp(favoriteInk, other.favoriteInk, t)!,
      brightness: t < 0.5 ? brightness : other.brightness,
      unit: _lerpDouble(unit, other.unit, t),
      radius: _lerpDouble(radius, other.radius, t),
      cardShadow: Offset.lerp(cardShadow, other.cardShadow, t)!,
      controlShadow: Offset.lerp(controlShadow, other.controlShadow, t)!,
      borderWidth: _lerpDouble(borderWidth, other.borderWidth, t),
      // The resolved roles, so a palette that leaves one to its fallback
      // still blends toward the other palette's real colour.
      primary: Color.lerp(primary, other.primary, t),
      onPrimary: Color.lerp(onPrimary, other.onPrimary, t),
      progress: Color.lerp(progress, other.progress, t),
      danger: Color.lerp(danger, other.danger, t),
      hairline: Color.lerp(hairline, other.hairline, t),
      menuBg: Color.lerp(menuBg, other.menuBg, t),
      menuInk: Color.lerp(menuInk, other.menuInk, t),
      menuMuted: Color.lerp(menuMuted, other.menuMuted, t),
      navSelectedBg: Color.lerp(navSelectedBg, other.navSelectedBg, t),
      navSelectedFg: Color.lerp(navSelectedFg, other.navSelectedFg, t),
      stripe: t < 0.5 ? stripe : other.stripe,
    );
  }

  static double _lerpDouble(double a, double b, double t) => a + (b - a) * t;
}

/// Touch-first platforms, where nothing hovers: the games grid keeps a tile's
/// file line on show there. Read from the theme so a test can pick one.
bool isTouchPlatform(BuildContext context) =>
    switch (Theme.of(context).platform) {
      TargetPlatform.android || TargetPlatform.iOS => true,
      _ => false,
    };

extension UiContext on BuildContext {
  UiTokens get ui => Theme.of(this).extension<UiTokens>() ?? UiTokens.standard;

  // An Android phone held sideways: too narrow for a sidebar, too wide for the
  // portrait single-column layout.
  bool get isLandscapePhone {
    final size = MediaQuery.sizeOf(this);
    return Theme.of(this).platform == TargetPlatform.android &&
        size.shortestSide < kBreakCompact &&
        size.width > size.height;
  }

  /// The desktop layout: wide enough for the side menu and not a phone on its
  /// side (which gets the slim rail instead).
  bool get hasSideMenuLayout =>
      MediaQuery.sizeOf(this).width >= kBreakWide && !isLandscapePhone;

  /// How high a button, field or switch box is: 36 for a mouse, 44 for a thumb.
  double get controlHeight => hasSideMenuLayout ? 36 : 44;
}
