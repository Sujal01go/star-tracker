import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../app/theme.dart';

/// Rendering visual styles, theme colors, and magnitude thresholds.
class StarRenderingStyle {
  final bool nightMode; // Red night-vision mode for dark adaptation
  final bool showConstellationLines;
  final bool showConstellationNames;
  final bool showConstellationArt;
  final bool showCelestialGrid;
  final bool showStarLabels;
  final bool showHorizon;
  final bool hideLeastFamousStars;
  final double limitingMagnitude;
  final double starSizeScale;

  const StarRenderingStyle({
    this.nightMode = false,
    this.showConstellationLines = true,
    this.showConstellationNames = true,
    this.showConstellationArt = true,
    this.showCelestialGrid = true,
    this.showStarLabels = true,
    this.showHorizon = true,
    this.hideLeastFamousStars = true,
    this.limitingMagnitude = 6.0,
    this.starSizeScale = 1.0,
  });

  // Background sky gradients (Alpine Slate matte carbon-slate)
  Color get skyZenithColor =>
      nightMode ? const Color(0xFF0A0202) : const Color(0xFF07090D);
  Color get skyHorizonColor =>
      nightMode ? const Color(0xFF1A0404) : const Color(0xFF11161F);
  Color get groundColor =>
      nightMode ? const Color(0xFF060000) : const Color(0xFF040507);

  // Line elements
  Color get constellationLineColor => nightMode
      ? const Color(0xAAFF3B30)
      : AstroTrackColors.accent.withValues(alpha: 0.56);
  Color get gridLineColor =>
      nightMode ? const Color(0x26FF3B30) : const Color(0x269EB0C7);
  Color get horizonLineColor => nightMode
      ? const Color(0x99FF3B30)
      : const Color(0x85C5D0DF);

  // Typography
  Color get textColor =>
      nightMode ? const Color(0xFFFF5E54) : AstroTrackColors.textPrimary;
  Color get secondaryTextColor =>
      nightMode ? const Color(0xAAFF453A) : AstroTrackColors.accent;
  Color get cardinalColor =>
      nightMode ? const Color(0xFFFF3B30) : const Color(0xFFC8D4E3);

  // Selection (Optical Amber finder reticle)
  Color get selectionColor =>
      nightMode ? const Color(0xFFFF3B30) : AstroTrackColors.amber;

  /// Computes rendered screen radius (in pixels) for a star given its apparent magnitude.
  double getStarRadius(double magnitude) {
    // Brighter stars (lower magnitude) have larger radius:
    // Pogson-inspired non-linear scaling
    final double baseRadius = (4.8 - (0.65 * magnitude)) * starSizeScale;
    return math.max(1.2, math.min(baseRadius, 7.5));
  }

  /// Calculates star alpha/opacity based on limiting magnitude fade.
  double getStarAlpha(double magnitude) {
    if (magnitude <= limitingMagnitude - 1.0) return 1.0;
    if (magnitude > limitingMagnitude) return 0.0;
    // Smooth fade near threshold
    return (limitingMagnitude - magnitude).clamp(0.1, 1.0);
  }

  StarRenderingStyle copyWith({
    bool? nightMode,
    bool? showConstellationLines,
    bool? showConstellationNames,
    bool? showConstellationArt,
    bool? showCelestialGrid,
    bool? showStarLabels,
    bool? showHorizon,
    bool? hideLeastFamousStars,
    double? limitingMagnitude,
    double? starSizeScale,
  }) {
    return StarRenderingStyle(
      nightMode: nightMode ?? this.nightMode,
      showConstellationLines:
          showConstellationLines ?? this.showConstellationLines,
      showConstellationNames:
          showConstellationNames ?? this.showConstellationNames,
      showConstellationArt: showConstellationArt ?? this.showConstellationArt,
      showCelestialGrid: showCelestialGrid ?? this.showCelestialGrid,
      showStarLabels: showStarLabels ?? this.showStarLabels,
      showHorizon: showHorizon ?? this.showHorizon,
      hideLeastFamousStars: hideLeastFamousStars ?? this.hideLeastFamousStars,
      limitingMagnitude: limitingMagnitude ?? this.limitingMagnitude,
      starSizeScale: starSizeScale ?? this.starSizeScale,
    );
  }
}
