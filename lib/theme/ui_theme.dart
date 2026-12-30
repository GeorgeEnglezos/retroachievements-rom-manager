import 'package:material_ui/material_ui.dart';
import 'ui_tokens.dart';

/// Builds the app-wide Material3 theme seeded to the given [UiTokens] palette
/// and attaches it as a theme extension.
ThemeData uiTheme(UiTokens t) {
  final scheme = ColorScheme.fromSeed(
    seedColor: t.accent,
    brightness: t.brightness,
  ).copyWith(
    // Material chrome (AppBar) uses the app background; dialogs and custom
    // widgets paint their own t.surface.
    surface: t.background,
    primary: t.primary,
    onPrimary: t.onPrimary,
    onSurface: t.text,
    error: t.danger,
    outline: t.border,
    outlineVariant: t.hairline,
  );

  // Controls: 36px tall, 6px corners. Cards and dialogs: 8px, hairline edge.
  // Standard density and no tap-target padding pin that 36 on every platform
  // (desktop's default compact density would take 8px off).
  const controlSize = Size(64, 36);
  const density = VisualDensity.standard;
  const tapTarget = MaterialTapTargetSize.shrinkWrap;
  const controlPadding = EdgeInsets.symmetric(horizontal: 14);
  final control = RoundedRectangleBorder(borderRadius: t.roundMd);
  final panel = RoundedRectangleBorder(
    borderRadius: t.roundLg,
    side: BorderSide(color: t.hairline, width: t.borderWidth),
  );
  const buttonText = TextStyle(
    fontFamily: UiFonts.family,
    fontSize: 14,
    fontWeight: FontWeight.w600,
  );
  OutlineInputBorder inputBorder(Color c) => OutlineInputBorder(
        borderRadius: t.roundMd,
        borderSide: BorderSide(color: c, width: t.borderWidth),
      );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: t.background,
    fontFamily: UiFonts.family,
    extensions: [t],
    // 14px base text; bodyLarge is what a bare TextField types in.
    textTheme: const TextTheme(bodyLarge: TextStyle(fontSize: 14)).apply(
      bodyColor: t.text,
      displayColor: t.text,
    ),
    dividerTheme: DividerThemeData(color: t.hairline, thickness: 1, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      isDense: true,
      filled: true,
      fillColor: t.surface,
      visualDensity: density,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      border: inputBorder(t.border),
      enabledBorder: inputBorder(t.border),
      focusedBorder: inputBorder(t.accent),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: t.primary,
        foregroundColor: t.onPrimary,
        minimumSize: controlSize,
        visualDensity: density,
        tapTargetSize: tapTarget,
        padding: controlPadding,
        textStyle: buttonText,
        shape: control,
      ),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        elevation: 0,
        minimumSize: controlSize,
        visualDensity: density,
        tapTargetSize: tapTarget,
        padding: controlPadding,
        textStyle: buttonText,
        shape: control,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: t.text,
        backgroundColor: t.surface,
        side: BorderSide(color: t.border, width: t.borderWidth),
        minimumSize: controlSize,
        visualDensity: density,
        tapTargetSize: tapTarget,
        padding: controlPadding,
        textStyle: buttonText.copyWith(fontWeight: FontWeight.w500),
        shape: control,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: t.text,
        minimumSize: controlSize,
        visualDensity: density,
        tapTargetSize: tapTarget,
        textStyle: buttonText.copyWith(fontWeight: FontWeight.w500),
        shape: control,
      ),
    ),
    // Sub-tabs read as an underlined strip on the page, not as a filled band:
    // the accent marks the active label and a hairline carries the rest.
    tabBarTheme: TabBarThemeData(
      labelColor: t.text,
      unselectedLabelColor: t.muted,
      indicatorColor: t.accent,
      indicatorSize: TabBarIndicatorSize.label,
      dividerColor: t.hairline,
      dividerHeight: t.borderWidth,
      labelStyle: const TextStyle(
          fontFamily: UiFonts.family, fontSize: 14, fontWeight: FontWeight.w600),
      unselectedLabelStyle: const TextStyle(
          fontFamily: UiFonts.family, fontSize: 14, fontWeight: FontWeight.w400),
      overlayColor: WidgetStatePropertyAll(t.accent.withValues(alpha: 0.06)),
    ),
    cardTheme: CardThemeData(
      shape: panel,
      color: t.surface,
      elevation: 0,
    ),
    dialogTheme: DialogThemeData(
      shape: panel,
      backgroundColor: t.surface,
      elevation: 0,
      titleTextStyle: TextStyle(
        fontFamily: UiFonts.family,
        fontSize: 18,
        height: 24 / 18,
        fontWeight: FontWeight.w600,
        color: t.text,
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: t.surface,
      elevation: 0,
      shape: panel,
    ),
  );
}
