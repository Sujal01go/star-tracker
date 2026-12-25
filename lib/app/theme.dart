import 'package:flutter/material.dart';

/// Alpine Slate — Swiss Observatory Instrument palette.
///
/// Matte carbon surfaces, glacier ice-blue optics, amber active reticles, and
/// high-contrast tabular instrumentation. Aligned with the root DESIGN.md.
class AstroTrackColors {
  static const background = Color(0xFF090B0E);
  static const surface = Color(0xFF12151B);
  static const surfaceRaised = Color(0xFF181C24);
  static const surfaceMuted = Color(0xFF0E1116);
  static const line = Color(0xFF272C36);
  static const hairline = Color(0x1AC8D4E3);
  static const textPrimary = Color(0xFFEEF2F7);
  static const textSecondary = Color(0xFF8AC6E0);
  static const textMuted = Color(0xFF7F8A9A);
  static const accent = Color(0xFF8AC6E0); // Glacier ice-blue
  static const action = Color(0xFFA7D8EE); // Primary ice fill
  static const actionStrong = Color(0xFFD8EFFA); // Bright CTA ice-white
  static const amber = Color(0xFFF29E4C); // Finder reticle, peak, setting
  static const live = Color(0xFF68C49E); // Live tracking / clear status
  static const accentStrong = Color(0xFF253040);
  static const accentSoft = Color(0x1F8AC6E0);
  static const warm = Color(0xFFF29E4C);
  static const secondary = Color(0xFF7FA2BD);
  static const danger = Color(0xFFE66E6E);
}

/// Shared typographic helpers (tabular figures for every live readout).
class AstroTrackType {
  static const tabular = [FontFeature.tabularFigures()];

  static const TextStyle display = TextStyle(
    color: AstroTrackColors.textPrimary,
    fontSize: 28,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.6,
    height: 1.1,
  );

  static const TextStyle sectionTitle = TextStyle(
    color: AstroTrackColors.textPrimary,
    fontSize: 16.5,
    fontWeight: FontWeight.w600,
    letterSpacing: -0.2,
  );

  static const TextStyle eyebrow = TextStyle(
    color: AstroTrackColors.textMuted,
    fontSize: 10.5,
    fontWeight: FontWeight.w600,
    letterSpacing: 0.7,
    fontFeatures: tabular,
  );

  static const TextStyle metricValue = TextStyle(
    color: AstroTrackColors.textPrimary,
    fontSize: 14,
    fontWeight: FontWeight.w600,
    fontFeatures: tabular,
  );
}

/// Application theme definitions for AstroTrack.
class AstroTrackTheme {
  static ThemeData darkTheme() {
    const scheme = ColorScheme.dark(
      primary: AstroTrackColors.action,
      secondary: AstroTrackColors.accent,
      tertiary: AstroTrackColors.amber,
      surface: AstroTrackColors.surface,
      error: AstroTrackColors.danger,
      onPrimary: AstroTrackColors.background,
      onSecondary: AstroTrackColors.background,
      onTertiary: AstroTrackColors.background,
      onSurface: AstroTrackColors.textPrimary,
      onSurfaceVariant: AstroTrackColors.textSecondary,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: AstroTrackColors.background,
      colorScheme: scheme,
      splashFactory: InkRipple.splashFactory,
      appBarTheme: const AppBarTheme(
        backgroundColor: Colors.transparent,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        iconTheme: IconThemeData(color: AstroTrackColors.textPrimary),
        titleTextStyle: TextStyle(
          color: AstroTrackColors.textPrimary,
          fontSize: 18,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
        ),
      ),
      cardTheme: CardThemeData(
        color: AstroTrackColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: AstroTrackColors.hairline, width: 0.8),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AstroTrackColors.actionStrong,
          foregroundColor: AstroTrackColors.background,
          disabledBackgroundColor: AstroTrackColors.surfaceRaised,
          disabledForegroundColor: AstroTrackColors.textMuted,
          minimumSize: const Size(48, 46),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13.5,
            letterSpacing: -0.1,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AstroTrackColors.textPrimary,
          minimumSize: const Size(48, 46),
          side: const BorderSide(color: AstroTrackColors.line, width: 0.9),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
          textStyle: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 13.5,
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: AstroTrackColors.textPrimary,
          minimumSize: const Size(44, 44),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: AstroTrackColors.accent,
          minimumSize: const Size(44, 44),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: AstroTrackColors.hairline,
        thickness: 0.75,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: AstroTrackColors.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AstroTrackColors.hairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: AstroTrackColors.hairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(
            color: AstroTrackColors.accent,
            width: 1.2,
          ),
        ),
        labelStyle: const TextStyle(color: AstroTrackColors.textMuted),
      ),
      sliderTheme: const SliderThemeData(
        activeTrackColor: AstroTrackColors.accent,
        inactiveTrackColor: AstroTrackColors.surfaceRaised,
        thumbColor: AstroTrackColors.textPrimary,
        overlayColor: Color(0x288AC6E0),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected)
              ? AstroTrackColors.background
              : AstroTrackColors.textMuted;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected)
              ? AstroTrackColors.accent
              : AstroTrackColors.surfaceRaised;
        }),
        trackOutlineColor: WidgetStateProperty.all(AstroTrackColors.line),
        overlayColor: const WidgetStatePropertyAll(Color(0x288AC6E0)),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: AstroTrackColors.surface,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: AstroTrackColors.surface,
        showDragHandle: true,
        dragHandleColor: AstroTrackColors.line,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: AstroTrackColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: const BorderSide(color: AstroTrackColors.hairline, width: 0.8),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AstroTrackColors.surfaceRaised,
        contentTextStyle: const TextStyle(
          color: AstroTrackColors.textPrimary,
          fontSize: 12.5,
        ),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: const BorderSide(color: AstroTrackColors.hairline, width: 0.75),
        ),
      ),
    );
  }

  /// High-contrast red night-vision theme to preserve retinal rhodopsin.
  static ThemeData nightVisionTheme() {
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: const Color(0xFF0A0202),
      colorScheme: const ColorScheme.dark(
        primary: Color(0xFFFF3B30),
        secondary: Color(0xFF881111),
        surface: Color(0xFF160404),
        error: Color(0xFFFF453A),
        onPrimary: Colors.white,
        onSurface: Color(0xFFFF6B63),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF0A0202),
        elevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      sliderTheme: const SliderThemeData(
        activeTrackColor: Color(0xFFFF3B30),
        thumbColor: Color(0xFFFF3B30),
        overlayColor: Color(0x33FF3B30),
      ),
    );
  }
}
