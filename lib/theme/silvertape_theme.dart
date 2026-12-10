// SilverTape — https://github.com/jeronimofs/silvertape-app
// Copyright 2026 Jerônimo Fagundes da Silva
// Licensed under the PolyForm Noncommercial License 1.0.0
// (see LICENSE). Required Notice: Copyright 2026 Jerônimo Fagundes da Silva.

import 'package:material_ui/material_ui.dart';

/// Unified SilverTape color tokens ("Editorial Calmo & Prata Fosca").
@immutable
class SilverTapeColors extends ThemeExtension<SilverTapeColors> {
  const SilverTapeColors({
    required this.background,
    required this.surface,
    required this.surfaceAlt,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.accent,
    required this.accentForeground,
    required this.accentSoft,
    required this.danger,
    required this.dangerSoft,
    required this.success,
    required this.successSoft,
  });

  final Color background;
  final Color surface;
  final Color surfaceAlt;
  final Color border;
  final Color textPrimary;
  final Color textSecondary;
  final Color accent;
  final Color accentForeground;
  final Color accentSoft;
  final Color danger;
  final Color dangerSoft;
  final Color success;
  final Color successSoft;

  static const SilverTapeColors light = SilverTapeColors(
    background: Color(0xFFF6F6F3),
    surface: Color(0xFFFFFFFF),
    surfaceAlt: Color(0xFFEDEDE8),
    border: Color(0xFFE2E2DC),
    textPrimary: Color(0xFF141517),
    textSecondary: Color(0xFF5F6368),
    accent: Color(0xFF2F5D8A),
    accentForeground: Color(0xFFFFFFFF),
    accentSoft: Color(0x1A2F5D8A),
    danger: Color(0xFFC92A2A),
    dangerSoft: Color(0x17C92A2A),
    success: Color(0xFF2B8A3E),
    successSoft: Color(0x1A2B8A3E),
  );

  static const SilverTapeColors dark = SilverTapeColors(
    background: Color(0xFF0E1014),
    surface: Color(0xFF161920),
    surfaceAlt: Color(0xFF1E232D),
    border: Color(0xFF272D39),
    textPrimary: Color(0xFFF0F2F5),
    textSecondary: Color(0xFF98A0AC),
    accent: Color(0xFF73A7DE),
    accentForeground: Color(0xFF0B121A),
    accentSoft: Color(0x2473A7DE),
    danger: Color(0xFFFF6B6B),
    dangerSoft: Color(0x24FF6B6B),
    success: Color(0xFF51CF66),
    successSoft: Color(0x2151CF66),
  );

  @override
  SilverTapeColors copyWith({
    Color? background,
    Color? surface,
    Color? surfaceAlt,
    Color? border,
    Color? textPrimary,
    Color? textSecondary,
    Color? accent,
    Color? accentForeground,
    Color? accentSoft,
    Color? danger,
    Color? dangerSoft,
    Color? success,
    Color? successSoft,
  }) {
    return SilverTapeColors(
      background: background ?? this.background,
      surface: surface ?? this.surface,
      surfaceAlt: surfaceAlt ?? this.surfaceAlt,
      border: border ?? this.border,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      accent: accent ?? this.accent,
      accentForeground: accentForeground ?? this.accentForeground,
      accentSoft: accentSoft ?? this.accentSoft,
      danger: danger ?? this.danger,
      dangerSoft: dangerSoft ?? this.dangerSoft,
      success: success ?? this.success,
      successSoft: successSoft ?? this.successSoft,
    );
  }

  @override
  SilverTapeColors lerp(ThemeExtension<SilverTapeColors>? other, double t) {
    if (other is! SilverTapeColors) return this;
    return SilverTapeColors(
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceAlt: Color.lerp(surfaceAlt, other.surfaceAlt, t)!,
      border: Color.lerp(border, other.border, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentForeground: Color.lerp(accentForeground, other.accentForeground, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerSoft: Color.lerp(dangerSoft, other.dangerSoft, t)!,
      success: Color.lerp(success, other.success, t)!,
      successSoft: Color.lerp(successSoft, other.successSoft, t)!,
    );
  }
}

/// Builds the unified cross-platform [ThemeData] for SilverTape (§8).
class SilverTapeTheme {
  const SilverTapeTheme._();

  static const double mobileBreakpoint = 720;
  static const double maxReadingWidth = 680;
  static const double cardRadius = 16;
  static const double controlRadius = 12;

  static ThemeData light() => _build(Brightness.light, SilverTapeColors.light);

  static ThemeData dark() => _build(Brightness.dark, SilverTapeColors.dark);

  static SilverTapeColors colorsOf(BuildContext context) {
    return Theme.of(context).extension<SilverTapeColors>() ??
        (Theme.of(context).brightness == Brightness.dark
            ? SilverTapeColors.dark
            : SilverTapeColors.light);
  }

  static ThemeData _build(Brightness brightness, SilverTapeColors colors) {
    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: colors.accent,
      onPrimary: colors.accentForeground,
      secondary: colors.surfaceAlt,
      onSecondary: colors.textPrimary,
      error: colors.danger,
      onError: colors.accentForeground,
      surface: colors.surface,
      onSurface: colors.textPrimary,
      outline: colors.border,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colors.background,
      dividerColor: colors.border,
      extensions: [colors],
      splashFactory: NoSplash.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: colors.surface,
        foregroundColor: colors.textPrimary,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: TextStyle(
          color: colors.textPrimary,
          fontSize: 16,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: colors.border,
        thickness: 1,
        space: 1,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: colors.accent,
          foregroundColor: colors.accentForeground,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(controlRadius),
          ),
          textStyle: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: colors.surfaceAlt,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(controlRadius),
          borderSide: BorderSide(color: colors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(controlRadius),
          borderSide: BorderSide(color: colors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(controlRadius),
          borderSide: BorderSide(color: colors.accent, width: 1.5),
        ),
      ),
    );
  }
}
